using System.ComponentModel;
using System.Runtime.InteropServices;
using static GifRelay.Native;

namespace GifRelay;

sealed class MainWindow
{
    static MainWindow current = null!;

    [STAThread]
    static void Main()
    {
        GdiplusStartup(out _, new() { Version = 1 }, 0);
        current = new MainWindow();
        current.Open();
        while (GetMessage(out var message, 0, 0, 0) > 0)
        {
            if (IsDialogMessage(current.window, message) != 0) continue;
            TranslateMessage(message);
            DispatchMessage(message);
        }
    }

    const uint WindowStyle = 0x02CF0000; // WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN
    const uint ButtonClicked = 0, FocusGained = 0x100, FocusLost = 0x200, TextChanged = 0x300;
    nint window, client, refresh, sync, import, search, status, font, heading, hovered;
    readonly nint background = CreateSolidBrush(Theme.Gdi(Theme.Canvas)), panel = CreateSolidBrush(Theme.Gdi(Theme.Panel));
    Gallery gallery = null!;
    Rect searchBox;
    int titleEnd;
    WindowContext context = null!;
    string[] clients = [];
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

    string SavedNote => links != null ? " Using saved favorites." : "";

    string? Selected
    {
        get;
        set
        {
            field = clients.Contains(value) ? value : null;
            SetText(client, field ?? "Choose Discord app");
            if (font != 0) Arrange();
        }
    }

    string Status { set => SetText(status, value); }

    unsafe void Open()
    {
        nint instance = GetModuleHandle(0);
        fixed (char* name = "GifRelay")
        {
            var type = new WindowClass
            {
                Bytes = (uint)sizeof(WindowClass), Procedure = &Procedure, Instance = instance,
                Cursor = LoadCursor(0, 32512), Background = background, Name = name
            };
            if (RegisterClass(type) == 0) throw new Win32Exception();
        }
        const int automatic = unchecked((int)0x80000000);
        window = CreateWindow(0, "GifRelay", "GifRelay", WindowStyle, automatic, 0, 776, 579, 0, 0, instance, 0);
        if (window == 0) throw new Win32Exception();
        context = new WindowContext(window);
        SynchronizationContext.SetSynchronizationContext(context);
        ExtractIcon(Environment.ProcessPath!, 0, out var large, out var small, 1);
        SendMessage(window, WM_SETICON, 1, large);
        SendMessage(window, WM_SETICON, 0, small);

        UseDarkFrame(window);

        const uint tab = 0x10000, button = tab | 0xB; // BS_OWNERDRAW
        client = Add("BUTTON", "Choose Discord app", button);
        refresh = Add("BUTTON", "Refresh from Discord", button);
        import = Add("BUTTON", "Import File…", button);
        sync = Add("BUTTON", "Wi-Fi Sync", button);
        search = Add("EDIT", "", tab | 0x80);
        gallery = new Gallery(window, instance);
        status = Add("STATIC", "", 0x80); // SS_NOPREFIX
        SendMessage(search, 0x1501, 1, "Search favorites");
        var dpi = GetDpiForWindow(window);
        var area = new Rect { Right = Scale(760), Bottom = Scale(540) };
        AdjustWindowRectExForDpi(ref area, WindowStyle, 0, 0, dpi);
        SetWindowPos(window, 0, 0, 0, area.Right - area.Left, area.Bottom - area.Top, 0x16);
        SetFonts();
        ShowWindow(window, 1);
        SetFocus(search);
        Start(LoadSaved);

        nint Add(string type, string text, uint style)
        {
            var control = CreateWindow(0, type, text, 0x50000000 | style, 0, 0, 0, 0, window, 0, instance, 0);
            return control != 0 ? control : throw new Win32Exception();
        }
    }

    [UnmanagedCallersOnly]
    static unsafe nint Procedure(nint window, uint message, nint w, nint l) => current.Handle(window, message, w, l);

    unsafe nint Handle(nint window, uint message, nint w, nint l)
    {
        switch (message)
        {
            case WM_RUN:
                context.Run();
                return 0;
            case WM_COMMAND when l != 0:
                Command(l, (uint)(w >> 16) & 0xFFFF);
                return 0;
            case WM_SIZE when status != 0:
                Arrange();
                return 0;
            case WM_GETMINMAXINFO:
                var dpi = GetDpiForWindow(window);
                ((int*)l)[6] = (int)(640 * dpi / 96);
                ((int*)l)[7] = (int)(400 * dpi / 96);
                return 0;
            case WM_DPICHANGED when status != 0:
                var area = *(Rect*)l;
                SetWindowPos(window, 0, area.Left, area.Top, area.Right - area.Left, area.Bottom - area.Top, 0x14);
                SetFonts();
                return 0;
            case WM_PAINT:
                Paint();
                return 0;
            case WM_DRAWITEM:
                DrawButton(*(DrawItem*)l);
                return 1;
            case WM_SETCURSOR when hovered != w:
                if (hovered != 0) InvalidateRect(hovered, 0, 0);
                InvalidateRect(hovered = w, 0, 0);
                break;
            case WM_MOUSEWHEEL:
                return SendMessage(gallery.Window, message, w, l);
            case WM_CTLCOLOREDIT:
            case WM_CTLCOLORSTATIC:
                bool editing = message == WM_CTLCOLOREDIT;
                SetBkColor(w, Theme.Gdi(editing ? Theme.Panel : Theme.Canvas));
                SetTextColor(w, Theme.Gdi(editing ? Theme.Text : Theme.Muted));
                return editing ? panel : background;
            case WM_CLOSE:
                session?.Cancel();
                DestroyWindow(window);
                return 0;
            case WM_DESTROY:
                PostQuitMessage(0);
                return 0;
        }
        return DefaultProcedure(window, message, w, l);
    }

    void Command(nint control, uint notice)
    {
        if (control == search && notice == TextChanged) ShowFavorites();
        else if (control == search && notice is FocusGained or FocusLost) InvalidateRect(window, searchBox, 0);
        else if (notice != ButtonClicked) return;
        else if (control == client) Start(ChooseClient);
        else if (control == refresh) Start(() => RefreshFavorites());
        else if (control == import) Start(Import);
        else if (control == sync) Start(Send);
    }

    async void Start(Func<Task> action)
    {
        await Task.Yield();
        try { await action(); }
        catch (Exception e) { Status = e.Message; }
    }

    int Scale(int size) => (int)(size * GetDpiForWindow(window) / 96);

    void SetFonts()
    {
        nint oldFont = font, oldHeading = heading;
        font = CreateFont(-Scale(13), 0, 0, 0, 400, 0, 0, 0, 1, 0, 0, 5, 0, "Segoe UI");
        heading = CreateFont(-Scale(20), 0, 0, 0, 700, 0, 0, 0, 1, 0, 0, 5, 0, "Segoe UI");
        foreach (var control in new[] { client, refresh, sync, import, search, status })
            SendMessage(control, WM_SETFONT, font, 1);
        gallery.Font = font;
        gallery.Heading = heading;
        if (oldFont != 0) DeleteObject(oldFont);
        if (oldHeading != 0) DeleteObject(oldHeading);
        Arrange();
    }

    int Measure(string text, nint face)
    {
        var context = GetDC(window);
        var previous = SelectObject(context, face);
        var area = new Rect();
        DrawText(context, text, text.Length, ref area, 0xC20); // DT_CALCRECT | DT_SINGLELINE | DT_NOPREFIX
        SelectObject(context, previous);
        ReleaseDC(window, context);
        return area.Right;
    }

    void Arrange()
    {
        GetClientRect(window, out var area);
        int edge = Scale(16), gap = Scale(8), row = Scale(34), note = Scale(36);
        int width = area.Right - 2 * edge, x = area.Right - edge, y = edge;
        foreach (var button in new[] { sync, import, refresh, client })
        {
            int wide = Measure(GetText(button), font) + Scale(button == client ? 42 : 26);
            x -= wide;
            Place(button, x, y, wide, row);
            x -= gap;
        }
        titleEnd = x;
        y += row + Scale(12);
        searchBox = new() { Left = edge, Top = y, Right = area.Right - edge, Bottom = y + row };
        int line = Scale(20);
        Place(search, edge + Scale(12), y + (row - line) / 2, width - Scale(24), line);
        y += row + Scale(14);
        Place(gallery.Window, edge, y, width, Math.Max(0, area.Bottom - edge - note - gap - y));
        Place(status, edge, area.Bottom - edge - note + Scale(8), width, note);
        gallery.Arrange();
        InvalidateRect(window, 0, 1);

        static void Place(nint control, int x, int y, int width, int height) =>
            SetWindowPos(control, 0, x, y, width, height, 0x14);
    }

    void Paint()
    {
        using var canvas = new Canvas(window);
        int edge = Scale(16), mark = Scale(38);
        var title = new Rect { Left = edge + mark + Scale(6), Top = edge, Right = titleEnd, Bottom = edge + Scale(34) };
        if (edge + mark <= titleEnd) canvas.Logo(edge - Scale(2), edge - Scale(1), mark);
        if (title.Left + Measure("GifRelay", heading) <= titleEnd)
            canvas.Text("GifRelay", heading, title, Theme.Text, TextLeft);
        canvas.Fill(searchBox, Theme.Panel, Scale(9));
        if (GetFocus() != search) return;
        var ring = searchBox;
        ring.Right--;
        ring.Bottom--;
        canvas.Outline(ring, Theme.Violet, Scale(9), Scale(2));
    }

    void DrawButton(in DrawItem item)
    {
        const uint pressed = 1, disabled = 4, focused = 0x10, hideFocus = 0x200;
        bool on = (item.State & disabled) == 0, primary = item.Window == sync;
        bool bright = on && (hovered == item.Window || (item.State & pressed) != 0);
        uint fill = !on ? Theme.Panel : primary ? (bright ? Theme.Mint : Theme.Violet) : bright ? Theme.Raised : Theme.Panel;
        uint ink = !on ? 0x6B6E82 : primary ? Theme.Ink : Theme.Text;
        using var canvas = new Canvas(item.Context, item.Area);
        canvas.Fill(item.Area, fill, Scale(9));
        var label = item.Area;
        if (item.Window == client)
        {
            label.Right -= Scale(16);
            var arrow = item.Area;
            arrow.Left = arrow.Right - Scale(28);
            canvas.Text("▾", font, arrow, on ? Theme.Mint : ink, TextMiddle);
        }
        canvas.Text(GetText(item.Window), font, label, ink, TextMiddle);
        if ((item.State & focused) == 0 || (item.State & hideFocus) != 0) return;
        var ring = item.Area;
        ring.Left += Scale(2);
        ring.Top += Scale(2);
        ring.Right -= Scale(3);
        ring.Bottom -= Scale(3);
        canvas.Outline(ring, primary ? Theme.Ink : Theme.Mint, Scale(7), Scale(1));
    }

    string? PickClient()
    {
        GetWindowRect(client, out var area);
        var menu = CreatePopupMenu();
        try
        {
            for (int i = 0; i < clients.Length; i++)
                AppendMenu(menu, clients[i] == Selected ? 8u : 0, i + 1, clients[i].Replace("&", "&&"));
            int chosen = TrackPopupMenu(menu, 0x100, area.Left, area.Bottom + Scale(4), 0, window, 0); // TPM_RETURNCMD
            return chosen > 0 ? clients[chosen - 1] : null;
        }
        finally { DestroyMenu(menu); }
    }

    // A disabled control that keeps the focus would swallow keyboard input.
    void Enable(bool enabled, params ReadOnlySpan<nint> controls)
    {
        foreach (var control in controls)
        {
            if (!enabled && GetFocus() == control) SetFocus(search);
            EnableWindow(control, enabled ? 1 : 0);
        }
    }

    async Task LoadSaved()
    {
        if (File.Exists(Cache)) LoadFile(Cache);
        await RefreshFavorites(keepImport: links != null && File.Exists(Imported));
    }

    async Task ChooseClient()
    {
        if (PickClient() is not { } choice) return;
        if (choice != Browse) Selected = choice;
        else
        {
            var path = PickPath(window, "Choose your Discord client’s profile folder",
                Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData));
            if (path == null) return;
            if (!DiscordProfile.FromFolder(path).Any())
                throw new InvalidDataException("No Discord profile found in this folder.");
            Directory.CreateDirectory(folder);
            File.WriteAllText(Custom, path);
            File.WriteAllText(Preference, Path.GetFileName(path));
            Selected = null;
        }
        await RefreshFavorites(true);
    }

    Task Import()
    {
        if (PickPath(window, "Import favorites", null) is { } path && LoadFile(path))
            File.WriteAllText(Imported, "");
        return Task.CompletedTask;
    }

    void ShowFavorites() => gallery.Show(favorites, GetText(search).Trim());

    async Task RefreshFavorites(bool switching = false, bool keepImport = false)
    {
        Enable(false, client, refresh, import, sync);
        if (switching)
        {
            links = null;
            favorites = [];
            ShowFavorites();
        }
        Status = "Looking for Discord favorites…";
        try
        {
            string? selected = Selected;
            if (selected == null && File.Exists(Preference)) selected = File.ReadAllText(Preference);
            var profiles = DiscordProfile.Find(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData)).ToList();
            profiles.AddRange(DiscordProfile.FindPackaged(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData)));
            if (File.Exists(Custom)) profiles.AddRange(DiscordProfile.FromFolder(File.ReadAllText(Custom)));
            var names = profiles.Select(p => p.Name).Distinct().ToArray();
            clients = [.. names, Browse];
            Selected = selected;
            if (keepImport)
            {
                Status = $"{favorites.Length} imported favorites ready to sync.{ExpiredNote}";
                return;
            }
            if (Selected == null && names.Length > 1)
            {
                var running = names.Where(name =>
                {
                    var processes = System.Diagnostics.Process.GetProcessesByName(name);
                    foreach (var process in processes) process.Dispose();
                    return processes.Length > 0;
                }).ToArray();
                if (running.Length == 1) Selected = running[0];
            }
            if (names.Length == 1) Selected = names[0];
            if (selected != null && names.Length > 0 && selected != Selected)
            {
                links = null;
                favorites = [];
                ShowFavorites();
            }
            if (names.Length > 1 && Selected == null)
            {
                Status = "Choose the Discord app you use.";
                links = null;
                favorites = [];
                ShowFavorites();
                return;
            }
            bool failed = false;
            foreach (var profile in profiles
                .Where(p => p.Name == Selected)
                .OrderByDescending(p => p.LastUsed))
            {
                Favorites? result = null;
                try { result = await Task.Run(profile.Read); }
                catch (Exception) { failed = true; }
                if (result == null) continue;
                Save(result);
                File.Delete(Imported);
                File.WriteAllText(Preference, profile.Name);
                return;
            }
            Status = (failed ? "Couldn’t read favorites. Reopen Discord and refresh."
                : "No favorites found yet. Open GIFs → Favorites in Discord, wait a moment, then refresh.") + SavedNote;
        }
        catch (Exception)
        {
            Status = "Couldn’t read favorites. Reopen Discord and refresh." + SavedNote;
        }
        finally
        {
            Enable(true, client, refresh, import);
            Enable(links != null, sync);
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
        catch (Exception e) { Status = $"Import failed. {e.Message}"; return false; }
    }

    void Save(Favorites list)
    {
        var data = list.Encode();
        Directory.CreateDirectory(folder);
        File.WriteAllBytes(Cache + ".tmp", data);
        File.Move(Cache + ".tmp", Cache, true);
        links = data;
        favorites = list.favorites;
        SetText(search, "");
        ShowFavorites();
        Enable(true, sync);
        Status = $"{list.favorites.Length} favorites ready to sync.{ExpiredNote}";
    }

    async Task Send()
    {
        if (session != null) { session.Cancel(); return; }
        if (links == null) return;
        session = new();
        Enable(false, client, refresh, import);
        SetText(sync, "Stop Sync");
        Arrange();
        Status = "Tap Find My Computer on your iPhone." + ExpiredNote;
        try
        {
            await Sync.Send(links, name => MessageBox(window, $"Send your favorite links to {name}?",
                "GifRelay", 0x124) == 6, session.Token);
            Status = "Favorite links saved on your iPhone.";
        }
        catch (OperationCanceledException) { Status = "Sync canceled or timed out."; }
        catch (Exception e) { Status = $"Sync failed. {e.Message}"; }
        finally
        {
            session.Dispose();
            session = null;
            SetText(sync, "Wi-Fi Sync");
            Arrange();
            Enable(true, client, refresh, import);
        }
    }
}
