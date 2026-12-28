using System.Runtime.InteropServices;
using static GifRelay.Native;

namespace GifRelay;

// Colors are 0xRRGGBB and match RelayTheme in Shared/LibraryViews.swift.
static class Theme
{
    public const uint Canvas = 0x13141F, Panel = 0x1F2130, Raised = 0x2B2E42, Mint = 0xA3F7D6, Violet = 0xAB99FF,
        Pink = 0xFFB6D2, Purple = 0x997AFF, Ink = 0x201E28, Text = 0xF2F1F8, Muted = 0xA3A5B8;

    public static uint Gdi(uint color) => (color & 0xFF) << 16 | color & 0xFF00 | color >> 16;
}

// Draws a window's paint request into a buffer, then copies it to the screen on disposal.
sealed unsafe class Canvas : IDisposable
{
    readonly nint window, target, memory, bitmap, original, graphics;
    readonly PaintInfo paint;
    public Rect Dirty => paint.Area;

    public Canvas(nint window)
    {
        this.window = window;
        target = BeginPaint(window, out paint);
        GetClientRect(window, out var area);
        memory = CreateCompatibleDC(target);
        bitmap = CreateCompatibleBitmap(target, Math.Max(1, area.Right), Math.Max(1, area.Bottom));
        original = SelectObject(memory, bitmap);
        GdipCreateFromHDC(memory, out graphics);
        Prepare();
        Fill(paint.Area, Theme.Canvas);
    }

    public Canvas(nint context, Rect area)
    {
        memory = context;
        GdipCreateFromHDC(context, out graphics);
        Prepare();
        Fill(area, Theme.Canvas);
    }

    void Prepare()
    {
        GdipSetSmoothingMode(graphics, 4);
        GdipSetPixelOffsetMode(graphics, 4);
        GdipSetInterpolationMode(graphics, 3);
        SetBkMode(memory, 1);
    }

    static nint Rounded(Rect area, float radius)
    {
        GdipCreatePath(0, out var path);
        float x = area.Left, y = area.Top, width = area.Right - x, height = area.Bottom - y, size = 2 * radius;
        if (radius <= 0) GdipAddPathRectangle(path, x, y, width, height);
        else
        {
            GdipAddPathArc(path, x, y, size, size, 180, 90);
            GdipAddPathArc(path, x + width - size, y, size, size, 270, 90);
            GdipAddPathArc(path, x + width - size, y + height - size, size, size, 0, 90);
            GdipAddPathArc(path, x, y + height - size, size, size, 90, 90);
            GdipClosePathFigure(path);
        }
        return path;
    }

    void FillPath(nint path, uint color)
    {
        GdipCreateSolidFill(0xFF000000 | color, out var brush);
        GdipFillPath(graphics, brush, path);
        GdipDeleteBrush(brush);
        GdipDeletePath(path);
    }

    public void Fill(Rect area, uint color, float radius = 0) => FillPath(Rounded(area, radius), color);

    public void Outline(Rect area, uint color, float radius, float width)
    {
        var path = Rounded(area, radius);
        Stroke(path, color, width);
    }

    void Stroke(nint path, uint color, float width)
    {
        GdipCreatePen1(0xFF000000 | color, width, 2, out var pen);
        GdipSetPenLineCap197819(pen, 2, 2, 0);
        GdipSetPenLineJoin(pen, 2);
        GdipDrawPath(graphics, pen, path);
        GdipDeletePen(pen);
        GdipDeletePath(path);
    }

    public void Picture(nint image, int width, int height, Rect area, float radius)
    {
        float wide = area.Right - area.Left, tall = area.Bottom - area.Top;
        float scale = Math.Max(wide / width, tall / height), cropWidth = wide / scale, cropHeight = tall / scale;
        GdipDrawImageRectRect(graphics, image, area.Left, area.Top, wide, tall, (width - cropWidth) / 2,
            (height - cropHeight) / 2, cropWidth, cropHeight, 2, 0, 0, 0);
        // GDI+ clipping leaves jagged corners, so paint the background over them instead.
        var corners = Rounded(area, radius);
        GdipAddPathRectangle(corners, area.Left - 1, area.Top - 1, wide + 2, tall + 2);
        FillPath(corners, Theme.Canvas);
    }

    public void Logo(float x, float y, float size)
    {
        float unit = size / 46;
        Card(2, 11, Theme.Pink);
        Card(10, 6, Theme.Purple);
        GdipCreatePath(0, out var arrow);
        Line(19, 20, 34, 20);
        GdipStartPathFigure(arrow);
        Line(28, 14, 34, 20);
        Line(34, 20, 28, 26);
        Stroke(arrow, Theme.Ink, 2.6f * unit);

        void Line(float left, float top, float right, float bottom) =>
            GdipAddPathLine(arrow, x + left * unit, y + top * unit, x + right * unit, y + bottom * unit);
        void Card(float left, float top, uint color)
        {
            var area = new Rect { Left = (int)(x + left * unit), Top = (int)(y + top * unit),
                Right = (int)(x + (left + 33) * unit), Bottom = (int)(y + (top + 28) * unit) };
            Fill(area, color, 8 * unit);
            Outline(area, Theme.Ink, 8 * unit, 2.6f * unit);
        }
    }

    public void Text(string text, nint font, Rect area, uint color, uint format)
    {
        GdipFlush(graphics, 1);
        var previous = SelectObject(memory, font);
        SetTextColor(memory, Theme.Gdi(color));
        DrawText(memory, text, text.Length, ref area, format | TextPlain);
        SelectObject(memory, previous);
    }

    public void Dispose()
    {
        GdipFlush(graphics, 1);
        GdipDeleteGraphics(graphics);
        if (window == 0) return;
        BitBlt(target, Dirty.Left, Dirty.Top, Dirty.Right - Dirty.Left, Dirty.Bottom - Dirty.Top, memory, Dirty.Left, Dirty.Top, 0xCC0020);
        SelectObject(memory, original);
        DeleteObject(bitmap);
        DeleteDC(memory);
        EndPaint(window, paint);
    }
}
