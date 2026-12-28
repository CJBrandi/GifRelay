using System.Collections.Concurrent;
using System.Runtime.InteropServices;

namespace GifRelay;

static unsafe partial class Native
{
    public const uint WM_DESTROY = 0x2, WM_SIZE = 0x5, WM_PAINT = 0xF, WM_CLOSE = 0x10, WM_ERASEBKGND = 0x14,
        WM_SETCURSOR = 0x20, WM_GETMINMAXINFO = 0x24, WM_DRAWITEM = 0x2B, WM_SETFONT = 0x30, WM_SETICON = 0x80,
        WM_GETDLGCODE = 0x87, WM_KEYDOWN = 0x100, WM_COMMAND = 0x111, WM_TIMER = 0x113, WM_VSCROLL = 0x115,
        WM_CTLCOLOREDIT = 0x133, WM_CTLCOLORSTATIC = 0x138, WM_LBUTTONDOWN = 0x201, WM_MOUSEWHEEL = 0x20A,
        WM_DPICHANGED = 0x2E0, WM_RUN = 0x8001;
    // DrawText formats: single line, vertically centered, with an ellipsis.
    public const uint TextPlain = 0x8820, TextLeft = 0x4, TextCenter = 0x5, TextMiddle = 0x5;

    [StructLayout(LayoutKind.Sequential)]
    public struct Rect { public int Left, Top, Right, Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    public struct Size { public int Width, Height; }

    [StructLayout(LayoutKind.Sequential)]
    public struct Message { public nint Window; public uint Id; public nint W, L; public uint Time; public int X, Y; }

    [StructLayout(LayoutKind.Sequential)]
    public struct WindowClass
    {
        public uint Bytes, Style;
        public delegate* unmanaged<nint, uint, nint, nint, nint> Procedure;
        public int ClassExtra, WindowExtra;
        public nint Instance, Icon, Cursor, Background;
        public char* Menu, Name;
        public nint SmallIcon;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct PaintInfo { public nint Context; public int Erase; public Rect Area; public int Restore, Update; public fixed byte Reserved[32]; }

    [StructLayout(LayoutKind.Sequential)]
    public struct ScrollInfo { public uint Bytes, Mask; public int Minimum, Maximum; public uint Page; public int Position, Track; }

    [StructLayout(LayoutKind.Sequential)]
    public struct DrawItem { public uint Type, Control, Item, Action, State; public nint Window, Context; public Rect Area; public nint Data; }

    [StructLayout(LayoutKind.Sequential)]
    public struct PropertyItem { public uint Id, Length; public ushort Type; public nint Value; }

    [LibraryImport("user32", EntryPoint = "RegisterClassExW", SetLastError = true)]
    public static partial ushort RegisterClass(in WindowClass type);
    [LibraryImport("user32", EntryPoint = "CreateWindowExW", SetLastError = true, StringMarshalling = StringMarshalling.Utf16)]
    public static partial nint CreateWindow(uint extended, string type, string text, uint style, int x, int y,
        int width, int height, nint parent, nint id, nint instance, nint data);
    [LibraryImport("user32", EntryPoint = "DefWindowProcW")]
    public static partial nint DefaultProcedure(nint window, uint message, nint w, nint l);
    [LibraryImport("user32", EntryPoint = "GetMessageW")]
    public static partial int GetMessage(out Message message, nint window, uint first, uint last);
    [LibraryImport("user32", EntryPoint = "IsDialogMessageW")]
    public static partial int IsDialogMessage(nint window, in Message message);
    [LibraryImport("user32")]
    public static partial int TranslateMessage(in Message message);
    [LibraryImport("user32", EntryPoint = "DispatchMessageW")]
    public static partial nint DispatchMessage(in Message message);
    [LibraryImport("user32", EntryPoint = "PostMessageW")]
    public static partial int PostMessage(nint window, uint message, nint w, nint l);
    [LibraryImport("user32", EntryPoint = "SendMessageW")]
    public static partial nint SendMessage(nint window, uint message, nint w, nint l);
    [LibraryImport("user32", EntryPoint = "SendMessageW", StringMarshalling = StringMarshalling.Utf16)]
    public static partial nint SendMessage(nint window, uint message, nint w, string l);
    [LibraryImport("user32")]
    public static partial void PostQuitMessage(int code);
    [LibraryImport("user32")]
    public static partial int DestroyWindow(nint window);
    [LibraryImport("user32")]
    public static partial int ShowWindow(nint window, int mode);
    [LibraryImport("user32")]
    public static partial int EnableWindow(nint window, int enabled);
    [LibraryImport("user32")]
    public static partial nint SetFocus(nint window);
    [LibraryImport("user32")]
    public static partial nint GetFocus();
    [LibraryImport("user32")]
    public static partial int InvalidateRect(nint window, nint area, int erase);
    [LibraryImport("user32")]
    public static partial int GetClientRect(nint window, out Rect area);
    [LibraryImport("user32")]
    public static partial int SetWindowPos(nint window, nint after, int x, int y, int width, int height, uint flags);
    [LibraryImport("user32")]
    public static partial int AdjustWindowRectExForDpi(ref Rect area, uint style, int menu, uint extended, uint dpi);
    [LibraryImport("user32")]
    public static partial uint GetDpiForWindow(nint window);
    [LibraryImport("user32", EntryPoint = "SetWindowTextW", StringMarshalling = StringMarshalling.Utf16)]
    public static partial int SetText(nint window, string text);
    [LibraryImport("user32", EntryPoint = "GetWindowTextLengthW")]
    public static partial int GetTextLength(nint window);
    [LibraryImport("user32", EntryPoint = "GetWindowTextW")]
    private static partial int GetText(nint window, char* text, int size);
    [LibraryImport("user32", EntryPoint = "MessageBoxW", StringMarshalling = StringMarshalling.Utf16)]
    public static partial int MessageBox(nint window, string text, string title, uint type);
    [LibraryImport("user32", EntryPoint = "LoadCursorW")]
    public static partial nint LoadCursor(nint instance, nint name);
    [LibraryImport("user32")]
    public static partial int InvalidateRect(nint window, in Rect area, int erase);
    [LibraryImport("user32")]
    public static partial int IsWindowVisible(nint window);
    [LibraryImport("user32")]
    public static partial int GetWindowRect(nint window, out Rect area);
    [LibraryImport("user32")]
    public static partial nint BeginPaint(nint window, out PaintInfo paint);
    [LibraryImport("user32")]
    public static partial int EndPaint(nint window, in PaintInfo paint);
    [LibraryImport("user32")]
    public static partial nint SetTimer(nint window, nint id, uint milliseconds, nint callback);
    [LibraryImport("user32")]
    public static partial int SetScrollInfo(nint window, int bar, in ScrollInfo info, int redraw);
    [LibraryImport("user32")]
    public static partial int GetScrollInfo(nint window, int bar, ref ScrollInfo info);
    [LibraryImport("user32", EntryPoint = "DrawTextW", StringMarshalling = StringMarshalling.Utf16)]
    public static partial int DrawText(nint context, string text, int length, ref Rect area, uint format);
    [LibraryImport("user32")]
    public static partial nint GetDC(nint window);
    [LibraryImport("user32")]
    public static partial int ReleaseDC(nint window, nint context);
    [LibraryImport("user32")]
    public static partial nint CreatePopupMenu();
    [LibraryImport("user32", EntryPoint = "AppendMenuW", StringMarshalling = StringMarshalling.Utf16)]
    public static partial int AppendMenu(nint menu, uint flags, nint id, string? text);
    [LibraryImport("user32")]
    public static partial int TrackPopupMenu(nint menu, uint flags, int x, int y, int reserved, nint window, nint area);
    [LibraryImport("user32")]
    public static partial int DestroyMenu(nint menu);
    [LibraryImport("gdi32")]
    public static partial nint CreateSolidBrush(uint color);
    [LibraryImport("gdi32")]
    public static partial int SetBkMode(nint context, int mode);
    [LibraryImport("gdi32")]
    public static partial nint CreateCompatibleDC(nint context);
    [LibraryImport("gdi32")]
    public static partial nint CreateCompatibleBitmap(nint context, int width, int height);
    [LibraryImport("gdi32")]
    public static partial nint SelectObject(nint context, nint item);
    [LibraryImport("gdi32")]
    public static partial int DeleteDC(nint context);
    [LibraryImport("gdi32")]
    public static partial int BitBlt(nint target, int x, int y, int width, int height, nint source, int left, int top, uint operation);
    [LibraryImport("gdi32")]
    public static partial uint SetBkColor(nint context, uint color);
    [LibraryImport("gdi32")]
    public static partial uint SetTextColor(nint context, uint color);
    [LibraryImport("gdi32")]
    public static partial int DeleteObject(nint item);
    [LibraryImport("gdi32", EntryPoint = "CreateFontW", StringMarshalling = StringMarshalling.Utf16)]
    public static partial nint CreateFont(int height, int width, int escapement, int orientation, int weight, uint italic,
        uint underline, uint strikeout, uint charset, uint output, uint clip, uint quality, uint pitch, string face);
    [LibraryImport("shell32", EntryPoint = "ExtractIconExW", StringMarshalling = StringMarshalling.Utf16)]
    public static partial uint ExtractIcon(string file, int index, out nint large, out nint small, uint count);
    [LibraryImport("kernel32", EntryPoint = "GetModuleHandleW")]
    public static partial nint GetModuleHandle(nint name);
    [LibraryImport("shell32", StringMarshalling = StringMarshalling.Utf16)]
    private static partial int SHCreateItemFromParsingName(string path, nint context, in Guid type, out nint item);
    [LibraryImport("ole32")]
    private static partial int CoCreateInstance(in Guid type, nint outer, uint context, in Guid contract, out nint item);

    [StructLayout(LayoutKind.Sequential)]
    public struct GdiplusInput { public uint Version; public nint Callback; public int NoThread, NoCodecs; }

    [LibraryImport("gdiplus")]
    public static partial int GdiplusStartup(out nint token, in GdiplusInput input, nint output);
    [LibraryImport("gdiplus")]
    public static partial int GdipCreateFromHDC(nint context, out nint graphics);
    [LibraryImport("gdiplus")]
    public static partial int GdipDeleteGraphics(nint graphics);
    [LibraryImport("gdiplus")]
    public static partial int GdipFlush(nint graphics, int intention);
    [LibraryImport("gdiplus")]
    public static partial int GdipSetSmoothingMode(nint graphics, int mode);
    [LibraryImport("gdiplus")]
    public static partial int GdipSetPixelOffsetMode(nint graphics, int mode);
    [LibraryImport("gdiplus")]
    public static partial int GdipSetInterpolationMode(nint graphics, int mode);
    [LibraryImport("gdiplus")]
    public static partial int GdipCreatePath(int fill, out nint path);
    [LibraryImport("gdiplus")]
    public static partial int GdipDeletePath(nint path);
    [LibraryImport("gdiplus")]
    public static partial int GdipStartPathFigure(nint path);
    [LibraryImport("gdiplus")]
    public static partial int GdipClosePathFigure(nint path);
    [LibraryImport("gdiplus")]
    public static partial int GdipAddPathArc(nint path, float x, float y, float width, float height, float start, float sweep);
    [LibraryImport("gdiplus")]
    public static partial int GdipAddPathLine(nint path, float left, float top, float right, float bottom);
    [LibraryImport("gdiplus")]
    public static partial int GdipAddPathRectangle(nint path, float x, float y, float width, float height);
    [LibraryImport("gdiplus")]
    public static partial int GdipCreateSolidFill(uint color, out nint brush);
    [LibraryImport("gdiplus")]
    public static partial int GdipDeleteBrush(nint brush);
    [LibraryImport("gdiplus")]
    public static partial int GdipFillPath(nint graphics, nint brush, nint path);
    [LibraryImport("gdiplus")]
    public static partial int GdipCreatePen1(uint color, float width, int unit, out nint pen);
    [LibraryImport("gdiplus")]
    public static partial int GdipDeletePen(nint pen);
    [LibraryImport("gdiplus")]
    public static partial int GdipSetPenLineCap197819(nint pen, int start, int end, int dash);
    [LibraryImport("gdiplus")]
    public static partial int GdipSetPenLineJoin(nint pen, int join);
    [LibraryImport("gdiplus")]
    public static partial int GdipDrawPath(nint graphics, nint pen, nint path);
    [LibraryImport("gdiplus")]
    public static partial int GdipDrawImageRectRect(nint graphics, nint image, float x, float y, float width, float height,
        float left, float top, float sourceWidth, float sourceHeight, int unit, nint attributes, nint callback, nint data);
    [LibraryImport("gdiplus")]
    public static partial int GdipLoadImageFromStream(nint stream, out nint image);
    [LibraryImport("gdiplus")]
    public static partial int GdipCreateBitmapFromHBITMAP(nint bitmap, nint palette, out nint image);
    [LibraryImport("gdiplus")]
    public static partial int GdipDisposeImage(nint image);
    [LibraryImport("gdiplus")]
    public static partial int GdipGetImageWidth(nint image, out int width);
    [LibraryImport("gdiplus")]
    public static partial int GdipGetImageHeight(nint image, out int height);
    [LibraryImport("gdiplus")]
    public static partial int GdipImageGetFrameCount(nint image, in Guid dimension, out uint count);
    [LibraryImport("gdiplus")]
    public static partial int GdipImageSelectActiveFrame(nint image, in Guid dimension, uint frame);
    [LibraryImport("gdiplus")]
    public static partial int GdipGetPropertyItemSize(nint image, uint id, out uint size);
    [LibraryImport("gdiplus")]
    public static partial int GdipGetPropertyItem(nint image, uint id, uint size, PropertyItem* item);
    [LibraryImport("shlwapi")]
    public static partial nint SHCreateMemStream(byte* data, uint size);
    [LibraryImport("dwmapi")]
    private static partial int DwmSetWindowAttribute(nint window, uint attribute, in uint value, uint size);
    [LibraryImport("uxtheme", StringMarshalling = StringMarshalling.Utf16)]
    private static partial int SetWindowTheme(nint window, string name, string? classes);
    [LibraryImport("kernel32", EntryPoint = "GetModuleHandleW", StringMarshalling = StringMarshalling.Utf16)]
    private static partial nint GetModuleHandle(string name);
    [LibraryImport("kernel32")]
    private static partial nint GetProcAddress(nint module, nint ordinal);

    // Older Windows 10 versions ignore the caption color and only use the dark title bar.
    public static void UseDarkFrame(nint window)
    {
        DwmSetWindowAttribute(window, 20, 1, 4);
        DwmSetWindowAttribute(window, 35, Theme.Gdi(Theme.Canvas), 4);
        // Dark menus and scroll bars need uxtheme's unnamed SetPreferredAppMode(ForceDark).
        var mode = (delegate* unmanaged<int, int>)GetProcAddress(GetModuleHandle("uxtheme.dll"), 135);
        if (mode != null) mode(2);
    }

    public static void UseDarkScrollBars(nint window) => SetWindowTheme(window, "DarkMode_Explorer", null);

    public static nint ShellThumbnail(string file, int size)
    {
        if (SHCreateItemFromParsingName(file, 0, new("bcc18b79-ba16-442f-80c4-8a59c30c463b"), out var item) < 0) return 0;
        const int thumbnailOnly = 0x8;
        nint bitmap;
        int result = ((delegate* unmanaged<nint, Size, int, nint*, int>)(*(nint**)item)[3])(
            item, new Size { Width = size, Height = size }, thumbnailOnly, &bitmap);
        Marshal.Release(item);
        return result < 0 ? 0 : bitmap;
    }

    public static string GetText(nint window)
    {
        var text = new char[GetTextLength(window) + 1];
        fixed (char* start = text) return new string(start, 0, GetText(window, start, text.Length));
    }

    // IFileOpenDialog is called through its vtable because Native AOT has no built-in COM interop.
    public static string? PickPath(nint owner, string title, string? folder)
    {
        const int cancelled = unchecked((int)0x800704C7);
        Marshal.ThrowExceptionForHR(CoCreateInstance(new("DC1C5A9C-E88A-4dde-A5A1-60F82A20AEF7"), 0, 1,
            new("d57c7288-d4ad-4768-be02-9d969532d960"), out var dialog));
        nint start = 0, chosen = 0;
        try
        {
            var calls = *(nint**)dialog;
            const uint fileSystem = 0x40, mustExist = 0x1000, pickFolders = 0x20, showHidden = 0x10000000;
            Marshal.ThrowExceptionForHR(((delegate* unmanaged<nint, uint, int>)calls[9])(dialog,
                fileSystem | (folder == null ? mustExist : pickFolders | showHidden)));
            fixed (char* text = title)
                Marshal.ThrowExceptionForHR(((delegate* unmanaged<nint, char*, int>)calls[17])(dialog, text));
            if (folder == null)
            {
                fixed (char* name = "GifRelay Discord export", pattern = "*.json")
                {
                    var filter = stackalloc char*[] { name, pattern };
                    Marshal.ThrowExceptionForHR(((delegate* unmanaged<nint, uint, char**, int>)calls[4])(dialog, 1, filter));
                }
            }
            else if (SHCreateItemFromParsingName(folder, 0, new("43826d1e-e718-42ee-bc55-a1e261c37bfe"), out start) >= 0)
                Marshal.ThrowExceptionForHR(((delegate* unmanaged<nint, nint, int>)calls[12])(dialog, start));
            int shown = ((delegate* unmanaged<nint, nint, int>)calls[3])(dialog, owner);
            if (shown == cancelled) return null;
            Marshal.ThrowExceptionForHR(shown);
            Marshal.ThrowExceptionForHR(((delegate* unmanaged<nint, nint*, int>)calls[20])(dialog, &chosen));
            char* path;
            Marshal.ThrowExceptionForHR(((delegate* unmanaged<nint, uint, char**, int>)(*(nint**)chosen)[5])(chosen, 0x80058000, &path));
            try { return new string(path); }
            finally { Marshal.FreeCoTaskMem((nint)path); }
        }
        finally
        {
            if (chosen != 0) Marshal.Release(chosen);
            if (start != 0) Marshal.Release(start);
            Marshal.Release(dialog);
        }
    }
}

// Resumes awaited work on the window's thread, including while a message box is open.
sealed class WindowContext(nint window) : SynchronizationContext
{
    readonly ConcurrentQueue<(SendOrPostCallback, object?)> work = new();

    public override void Post(SendOrPostCallback callback, object? state)
    {
        work.Enqueue((callback, state));
        Native.PostMessage(window, Native.WM_RUN, 0, 0);
    }

    public void Run()
    {
        if (work.TryDequeue(out var item)) item.Item1(item.Item2);
    }
}
