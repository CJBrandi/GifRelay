namespace GifRelay;

sealed class MainWindow : Form
{
    [STAThread]
    static void Main()
    {
        ApplicationConfiguration.Initialize();
        Application.Run(new MainWindow());
    }

    readonly Button refresh = new() { Text = "Refresh from Discord", AutoSize = true, Enabled = false };
    readonly Button import = new() { Text = "Import File…", AutoSize = true };
    readonly Button sync = new() { Text = "Wi-Fi Sync", AutoSize = true, Enabled = false };
    readonly Label status = new() { AutoSize = true, Margin = new Padding(8, 9, 0, 0) };
    readonly ComboBox client = new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = 150 };
    readonly TextBox search = new() { PlaceholderText = "Search favorites", Dock = DockStyle.Top };
    readonly ListBox library = new() { Dock = DockStyle.Fill, IntegralHeight = false, BorderStyle = BorderStyle.None };
    Favorite[] favorites = [];
    readonly string folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "GifRelay");
    string Cache => Path.Combine(folder, "favorites.json");
    byte[]? links;
    CancellationTokenSource? session;
    const string Browse = "Choose profile folder…";
    string Custom => Path.Combine(folder, "profile.txt");
    string Preference => Path.Combine(folder, "client.txt");
    string Imported => Path.Combine(folder, "imported");
    string ExpiredNote => favorites.Count(f => f.Expired()) is > 0 and var count
        ? $" {count} expired. Open Favorites in Discord, then refresh." : "";

    public MainWindow()
    {
        Text = "GifRelay";
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        ClientSize = new Size(690, 480);
        MinimumSize = new Size(520, 320);
        Padding = new Padding(16);
        BackColor = SystemColors.Window;
        var toolbar = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true, Padding = new Padding(0, 0, 0, 8) };
        toolbar.Controls.AddRange([client, refresh, sync, import]);
        status.Dock = DockStyle.Bottom;
        status.Padding = new Padding(0, 10, 0, 0);
        Controls.AddRange([library, search, toolbar, status]);
        search.TextChanged += (_, _) => ShowFavorites();
        Shown += async (_, _) =>
        {
            if (File.Exists(Cache)) LoadFile(Cache);
            await RefreshFavorites(keepImport: links != null && File.Exists(Imported));
        };
        client.SelectionChangeCommitted += async (_, _) =>
        {
            if (client.SelectedItem as string == Browse)
            {
                using var picker = new FolderBrowserDialog { Description = "Choose your Discord client’s profile folder",
                    InitialDirectory = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData) };
                client.SelectedIndex = -1;
                if (picker.ShowDialog(this) == DialogResult.OK)
                {
                    try
                    {
                        if (!DiscordProfile.FromFolder(picker.SelectedPath).Any())
                            throw new InvalidDataException("No Discord profile found in this folder.");
                        Directory.CreateDirectory(folder);
                        File.WriteAllText(Custom, picker.SelectedPath);
                        File.WriteAllText(Preference, Path.GetFileName(picker.SelectedPath));
                    }
                    catch (Exception e) { status.Text = e.Message; return; }
                }
            }
            await RefreshFavorites(true);
        };
        refresh.Click += async (_, _) => await RefreshFavorites();
        import.Click += (_, _) =>
        {
            using var picker = new OpenFileDialog { Filter = "GifRelay Discord export|*.json" };
            if (picker.ShowDialog(this) == DialogResult.OK && LoadFile(picker.FileName))
                File.WriteAllText(Imported, "");
        };
        sync.Click += async (_, _) => await Send();
        FormClosing += (_, _) => session?.Cancel();
    }

    void ShowFavorites()
    {
        library.BeginUpdate();
        try
        {
            library.Items.Clear();
            foreach (var row in favorites)
            {
                var url = new Uri(row.url);
                var title = Uri.UnescapeDataString(url.Segments.Last()).TrimEnd('/').Replace('-', ' ').Replace('_', ' ');
                if (title.Contains(search.Text.Trim(), StringComparison.OrdinalIgnoreCase))
                    library.Items.Add($"  {title}    ·    {url.Host}");
            }
        }
        finally { library.EndUpdate(); }
    }

    async Task RefreshFavorites(bool switching = false, bool keepImport = false)
    {
        client.Enabled = refresh.Enabled = import.Enabled = sync.Enabled = false;
        if (switching)
        {
            links = null;
            favorites = [];
            ShowFavorites();
        }
        status.Text = "Looking for Discord favorites…";
        try
        {
            string? selected = client.SelectedItem as string;
            if (selected == null && File.Exists(Preference)) selected = File.ReadAllText(Preference);
            string root = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
            var profiles = DiscordProfile.Find(root).ToList();
            if (File.Exists(Custom)) profiles.AddRange(DiscordProfile.FromFolder(File.ReadAllText(Custom)));
            var names = profiles.Select(p => p.Name).Distinct().ToArray();
            client.Items.Clear();
            client.Items.AddRange(names);
            client.Items.Add(Browse);
            client.SelectedItem = selected;
            if (keepImport)
            {
                status.Text = $"{favorites.Length} imported favorites ready to sync.{ExpiredNote}";
                return;
            }
            if (client.SelectedIndex < 0 && names.Length > 1)
            {
                var running = names.Where(name =>
                {
                    var processes = System.Diagnostics.Process.GetProcessesByName(name);
                    foreach (var process in processes) process.Dispose();
                    return processes.Length > 0;
                }).ToArray();
                if (running.Length == 1) client.SelectedItem = running[0];
            }
            if (names.Length == 1) client.SelectedIndex = 0;
            if (selected != null && names.Length > 0 && selected != client.SelectedItem as string)
            {
                links = null;
                favorites = [];
                ShowFavorites();
            }
            if (names.Length > 1 && client.SelectedIndex < 0)
            {
                status.Text = "Choose the Discord app you use.";
                links = null;
                favorites = [];
                ShowFavorites();
                return;
            }
            foreach (var profile in profiles.Where(p => p.Name == client.SelectedItem as string))
            {
                var result = await Task.Run(profile.Read);
                if (result == null) continue;
                Save(result);
                File.Delete(Imported);
                File.WriteAllText(Preference, profile.Name);
                return;
            }
            status.Text = "Open GIFs → Favorites in Discord and click Refresh from Discord.";
            if (links != null) status.Text += " Using saved favorites.";
        }
        catch (Exception)
        {
            status.Text = "Couldn’t read favorites. Reopen Discord and refresh.";
            if (links != null) status.Text += " Using saved favorites.";
        }
        finally
        {
            client.Enabled = refresh.Enabled = import.Enabled = true;
            sync.Enabled = links != null;
        }
    }

    bool LoadFile(string file)
    {
        try
        {
            if (new FileInfo(file).Length > Favorites.Limit) throw new InvalidDataException("File exceeds 2 MiB.");
            Save(Favorites.Parse(File.ReadAllText(file)));
            return true;
        }
        catch (Exception e) { status.Text = $"Import failed. {e.Message}"; return false; }
    }

    void Save(Favorites list)
    {
        var data = list.Encode();
        Directory.CreateDirectory(folder);
        File.WriteAllBytes(Cache + ".tmp", data);
        File.Move(Cache + ".tmp", Cache, true);
        links = data;
        favorites = list.favorites;
        search.Clear();
        ShowFavorites();
        sync.Enabled = true;
        status.Text = $"{list.favorites.Length} favorites ready to sync.{ExpiredNote}";
    }

    async Task Send()
    {
        if (session != null) { session.Cancel(); return; }
        if (links == null) return;
        session = new();
        client.Enabled = refresh.Enabled = import.Enabled = false;
        sync.Text = "Stop Sync";
        status.Text = "Tap Find My Computer on your iPhone." + ExpiredNote;
        try
        {
            await Sync.Send(links, name => MessageBox.Show(this, $"Send your favorite links to {name}?",
                "GifRelay", MessageBoxButtons.YesNo, MessageBoxIcon.Question,
                MessageBoxDefaultButton.Button2) == DialogResult.Yes, session.Token);
            status.Text = "Favorite links saved on your iPhone.";
        }
        catch (OperationCanceledException) { status.Text = "Sync canceled or timed out."; }
        catch (Exception e) { status.Text = $"Sync failed. {e.Message}"; }
        finally
        {
            session.Dispose();
            session = null;
            sync.Text = "Wi-Fi Sync";
            client.Enabled = refresh.Enabled = true;
            import.Enabled = true;
        }
    }
}
