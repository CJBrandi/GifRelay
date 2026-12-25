using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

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
    readonly Button import = new() { Text = "Import export…", AutoSize = true };
    readonly Button sync = new() { Text = "Wi-Fi Sync", AutoSize = true, Enabled = false };
    readonly Label status = new() { AutoSize = true, Margin = new Padding(8, 9, 0, 0) };
    readonly WebView2 browser = new() { Dock = DockStyle.Fill };
    readonly string folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "GifRelay");
    string Cache => Path.Combine(folder, "favorites.json");
    byte[]? links;
    CancellationTokenSource? session;
    TaskCompletionSource<string>? request;

    public MainWindow()
    {
        Text = "GifRelay";
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        ClientSize = new Size(1080, 760);
        MinimumSize = new Size(720, 540);
        var toolbar = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true, Padding = new Padding(8) };
        toolbar.Controls.AddRange([refresh, import, sync, status]);
        Controls.Add(browser);
        Controls.Add(toolbar);
        Shown += async (_, _) => await Initialize();
        refresh.Click += async (_, _) => await RefreshFavorites();
        import.Click += (_, _) =>
        {
            using var picker = new OpenFileDialog { Filter = "GifRelay Discord export|*.json" };
            if (picker.ShowDialog(this) == DialogResult.OK) LoadFile(picker.FileName);
        };
        sync.Click += async (_, _) => await Send();
        FormClosing += (_, _) => session?.Cancel();
    }

    async Task Initialize()
    {
        status.Text = "Sign in to Discord, then refresh your favorites.";
        if (File.Exists(Cache)) LoadFile(Cache);
        try
        {
            var environment = await CoreWebView2Environment.CreateAsync(null, Path.Combine(folder, "Browser"));
            await browser.EnsureCoreWebView2Async(environment);
            var web = browser.CoreWebView2;
            web.NavigationStarting += (_, e) => e.Cancel = !IsDiscord(e.Uri);
            web.NewWindowRequested += (_, e) => e.Handled = true;
            web.WebMessageReceived += (_, e) =>
            {
                if (IsDiscord(e.Source)) request?.TrySetResult(e.WebMessageAsJson);
            };
            web.Navigate("https://discord.com/app");
            refresh.Enabled = true;
        }
        catch (Exception e) { status.Text = $"Check Microsoft Edge WebView2 Runtime. {e.Message}"; }
    }

    static bool IsDiscord(string address) => Uri.TryCreate(address, UriKind.Absolute, out var url) &&
        url.Scheme == "https" && url.IsDefaultPort && url.Host == "discord.com";

    async Task RefreshFavorites()
    {
        refresh.Enabled = import.Enabled = sync.Enabled = false;
        try
        {
            using var reader = new StreamReader(typeof(MainWindow).Assembly.GetManifestResourceStream("Favorites.js")!);
            request = new(TaskCreationOptions.RunContinuationsAsynchronously);
            var script = reader.ReadToEnd();
            await browser.ExecuteScriptAsync($"({script}).then(rows => chrome.webview.postMessage(rows))");
            var rows = await request.Task.WaitAsync(TimeSpan.FromSeconds(15));
            if (rows is "null" or "[]") status.Text = "Sign in, open GIFs → Favorites and refresh again.";
            else Save(Favorites.Parse($$"""{"format":"{{Favorites.Format}}","favorites":{{rows}}}"""));
        }
        catch (Exception e) { status.Text = $"Refresh failed. {e.Message}"; }
        finally
        {
            request = null;
            refresh.Enabled = import.Enabled = true;
            sync.Enabled = links != null;
        }
    }

    void LoadFile(string file)
    {
        try
        {
            if (new FileInfo(file).Length > Favorites.Limit) throw new InvalidDataException("File exceeds 2 MiB.");
            Save(Favorites.Parse(File.ReadAllText(file)));
        }
        catch (Exception e) { status.Text = $"Import failed. {e.Message}"; }
    }

    void Save(Favorites list)
    {
        var data = list.Encode();
        Directory.CreateDirectory(folder);
        File.WriteAllBytes(Cache + ".tmp", data);
        File.Move(Cache + ".tmp", Cache, true);
        links = data;
        sync.Enabled = true;
        status.Text = $"{list.favorites.Length} favorites ready to sync.";
    }

    async Task Send()
    {
        if (session != null) { session.Cancel(); return; }
        if (links == null) return;
        session = new();
        refresh.Enabled = import.Enabled = false;
        sync.Text = "Stop Sync";
        status.Text = "Tap Find My Computer on your iPhone.";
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
            refresh.Enabled = browser.CoreWebView2 != null;
            import.Enabled = true;
        }
    }
}
