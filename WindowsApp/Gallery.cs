using System.ComponentModel;
using System.Runtime.InteropServices;
using static GifRelay.Native;

namespace GifRelay;

// The scrolling grid of previews. Only visible tiles load and animate.
sealed class Gallery
{
    sealed class Tile(Favorite favorite)
    {
        public readonly Favorite Favorite = favorite;
        public readonly string Title = Media.Title(favorite);
        public Preview? Preview;
        public bool Loading, Failed;
        public long Seen;
    }

    const int Budget = 48 * 1024 * 1024;
    static Gallery current = null!;
    Dictionary<Favorite, Tile> tiles = [];
    Tile[] shown = [];
    int scroll, wheel, columns = 1, width, viewport;
    public readonly nint Window;
    public nint Font { get; set; }
    public nint Heading { get; set; }

    public unsafe Gallery(nint parent, nint instance)
    {
        current = this;
        fixed (char* name = "GifRelayGallery")
        {
            var type = new WindowClass
            {
                Bytes = (uint)sizeof(WindowClass), Procedure = &Procedure, Instance = instance,
                Cursor = LoadCursor(0, 32512), Name = name
            };
            if (RegisterClass(type) == 0) throw new Win32Exception();
        }
        Window = CreateWindow(0, "GifRelayGallery", "Favorite GIFs", 0x50210000, 0, 0, 0, 0, parent, 0, instance, 0);
        if (Window == 0) throw new Win32Exception();
        UseDarkScrollBars(Window);
        SetTimer(Window, 1, 40, 0);
    }

    int Scale(int size) => (int)(size * GetDpiForWindow(Window) / 96);
    int Gap => Scale(12);
    int Picture => Scale(112);
    int Pitch => Picture + Scale(38);
    int Rows => (shown.Length + columns - 1) / columns;

    public void Show(Favorite[] favorites, string filter)
    {
        var previous = tiles;
        tiles = favorites.ToDictionary(f => f, f => previous.GetValueOrDefault(f) ?? new Tile(f));
        foreach (var (favorite, tile) in previous)
            if (!tiles.ContainsKey(favorite)) Unload(tile);
        shown = [.. favorites.Select(f => tiles[f]).Where(t => t.Title.Contains(filter, StringComparison.OrdinalIgnoreCase))];
        scroll = 0;
        Arrange();
    }

    static void Unload(Tile tile)
    {
        tile.Preview?.Dispose();
        tile.Preview = null;
    }

    public unsafe void Arrange()
    {
        GetClientRect(Window, out var area);
        viewport = area.Bottom;
        columns = Math.Max(1, (area.Right + Gap) / (Scale(132) + Gap));
        width = (area.Right - (columns - 1) * Gap) / columns;
        ScrollTo(scroll);
        var range = new ScrollInfo { Bytes = (uint)sizeof(ScrollInfo), Mask = 7, Maximum = Math.Max(0, Rows * Pitch - 1),
            Page = (uint)Math.Max(0, viewport), Position = scroll };
        SetScrollInfo(Window, 1, range, 1);
        InvalidateRect(Window, 0, 0);
    }

    unsafe void ScrollTo(int position)
    {
        position = Math.Clamp(position, 0, Math.Max(0, Rows * Pitch - viewport));
        if (position == scroll) return;
        scroll = position;
        var place = new ScrollInfo { Bytes = (uint)sizeof(ScrollInfo), Mask = 4, Position = scroll };
        SetScrollInfo(Window, 1, place, 1);
        InvalidateRect(Window, 0, 0);
    }

    (int First, int Last) Visible => shown.Length == 0 || viewport <= 0 ? (0, 0)
        : (scroll / Pitch * columns, Math.Min(shown.Length, ((scroll + viewport - 1) / Pitch + 1) * columns));

    Rect Place(int index)
    {
        int x = index % columns * (width + Gap), y = index / columns * Pitch - scroll;
        return new() { Left = x, Top = y, Right = x + width, Bottom = y + Picture };
    }

    bool IsVisible(Tile tile)
    {
        var (first, last) = Visible;
        return Array.IndexOf(shown, tile, first, last - first) >= 0;
    }

    void Tick()
    {
        if (IsWindowVisible(Window) == 0) return;
        var now = Environment.TickCount64;
        var (first, last) = Visible;
        for (int i = first; i < last; i++)
        {
            var tile = shown[i];
            tile.Seen = now;
            if (tile.Preview == null && !tile.Loading && !tile.Failed) Load(tile);
            if (tile.Preview?.Advance(now) != true) continue;
            var area = Place(i);
            InvalidateRect(Window, area, 0);
        }
    }

    async void Load(Tile tile)
    {
        tile.Loading = true;
        try
        {
            // Skip tiles that were only scrolled past.
            await Task.Delay(90);
            if (!IsVisible(tile)) return;
            bool abandoned = false;
            var preview = await Preview.Load(tile.Favorite, () => !(abandoned = !IsVisible(tile)));
            if (preview == null) tile.Failed = !abandoned;
            else if (tiles.GetValueOrDefault(tile.Favorite) == tile) tile.Preview = preview;
            else preview.Dispose();
            Trim();
        }
        catch (Exception) { tile.Failed = true; }
        finally
        {
            tile.Loading = false;
            InvalidateRect(Window, 0, 0);
        }
    }

    void Trim()
    {
        long total = tiles.Values.Sum(t => (long)(t.Preview?.Bytes ?? 0));
        foreach (var tile in tiles.Values.Where(t => t.Preview != null).OrderBy(t => t.Seen).ToArray())
        {
            if (total <= Budget) return;
            if (IsVisible(tile)) continue;
            total -= tile.Preview!.Bytes;
            Unload(tile);
        }
    }

    void Paint()
    {
        using var canvas = new Canvas(Window);
        if (shown.Length == 0)
        {
            GetClientRect(Window, out var area);
            int size = Scale(64), top = Math.Max(0, area.Bottom / 2 - Scale(68));
            canvas.Logo((area.Right - size) / 2f, top, size);
            var line = new Rect { Right = area.Right, Top = top + size + Scale(10), Bottom = top + size + Scale(34) };
            canvas.Text(tiles.Count == 0 ? "No GIFs yet" : "No matching GIFs", Heading, line, Theme.Text, TextCenter);
            line.Top += Scale(26);
            line.Bottom += Scale(26);
            canvas.Text(tiles.Count == 0 ? "Refresh to load your favorites from Discord." : "Try another search.",
                Font, line, Theme.Muted, TextCenter);
            return;
        }
        var (first, last) = Visible;
        for (int i = first; i < last; i++)
        {
            var tile = shown[i];
            var area = Place(i);
            var name = new Rect { Left = area.Left, Right = area.Right, Top = area.Bottom + Scale(5), Bottom = area.Bottom + Scale(25) };
            if (area.Top >= canvas.Dirty.Bottom || name.Bottom <= canvas.Dirty.Top ||
                area.Left >= canvas.Dirty.Right || area.Right <= canvas.Dirty.Left) continue;
            canvas.Fill(area, Theme.Panel, Scale(10));
            if (tile.Preview is { } preview) canvas.Picture(preview.Image, preview.Width, preview.Height, area, Scale(10));
            else canvas.Text(tile.Failed ? "Retry preview" : "Loading…", Font, area, tile.Failed ? Theme.Violet : Theme.Muted, TextMiddle);
            canvas.Text(tile.Title, Font, name, Theme.Text, TextCenter);
        }
    }

    void Click(int x, int y)
    {
        SetFocus(Window);
        var (first, last) = Visible;
        for (int i = first; i < last; i++)
        {
            var area = Place(i);
            if (x < area.Left || x >= area.Right || y < area.Top || y >= area.Bottom) continue;
            shown[i].Failed = false;
            InvalidateRect(Window, area, 0);
        }
    }

    [UnmanagedCallersOnly]
    static unsafe nint Procedure(nint window, uint message, nint w, nint l) => current.Handle(window, message, w, l);

    unsafe nint Handle(nint window, uint message, nint w, nint l)
    {
        switch (message)
        {
            case WM_PAINT: Paint(); return 0;
            case WM_ERASEBKGND: return 1;
            case WM_SIZE when Window != 0: Arrange(); return 0;
            case WM_TIMER: Tick(); return 0;
            case WM_GETDLGCODE: return 1; // DLGC_WANTARROWS
            case WM_LBUTTONDOWN: Click((short)l, (short)(l >> 16)); return 0;
            case WM_MOUSEWHEEL:
                wheel += (short)(w >> 16) * Scale(100);
                ScrollTo(scroll - wheel / 120);
                wheel %= 120;
                return 0;
            case WM_KEYDOWN:
                if (w is 0x21 or 0x22 or 0x23 or 0x24 or 0x26 or 0x28)
                    ScrollTo(w switch { 0x21 => scroll - viewport, 0x22 => scroll + viewport, 0x23 => int.MaxValue,
                        0x24 => 0, 0x26 => scroll - Scale(50), _ => scroll + Scale(50) });
                return 0;
            case WM_VSCROLL:
                var place = new ScrollInfo { Bytes = (uint)sizeof(ScrollInfo), Mask = 16 };
                GetScrollInfo(window, 1, ref place);
                ScrollTo((int)(w & 0xFFFF) switch { 0 => scroll - Scale(50), 1 => scroll + Scale(50), 2 => scroll - viewport,
                    3 => scroll + viewport, 4 or 5 => place.Track, 6 => 0, 7 => int.MaxValue, _ => scroll });
                return 0;
        }
        return DefaultProcedure(window, message, w, l);
    }
}
