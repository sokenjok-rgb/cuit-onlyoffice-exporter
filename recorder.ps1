# Slide Recorder & Auto-Flipper 6.0 (Multi-Tab Background Extension Bridge + Instant Zero-Cache Preview + Animated Catalog + Storage + 4-Tier Quality)
$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$csharp = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;

namespace SlideRecorder5
{
    public static class Native
    {
        public const uint INPUT_MOUSE = 0;
        public const uint INPUT_KEYBOARD = 1;
        public const uint KEYEVENTF_EXTENDEDKEY = 0x0001;
        public const uint KEYEVENTF_KEYUP = 0x0002;
        public const uint MOUSEEVENTF_LEFTDOWN = 0x0002;
        public const uint MOUSEEVENTF_LEFTUP = 0x0004;
        public const uint MOUSEEVENTF_WHEEL = 0x0800;
        public const uint GA_ROOT = 2;
        public const int SW_RESTORE = 9;

        [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X; public int Y; }
        [StructLayout(LayoutKind.Sequential)] public struct INPUT { public uint type; public InputUnion U; }

        [StructLayout(LayoutKind.Explicit)]
        public struct InputUnion
        {
            [FieldOffset(0)] public MOUSEINPUT mi;
            [FieldOffset(0)] public KEYBDINPUT ki;
            [FieldOffset(0)] public HARDWAREINPUT hi;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct MOUSEINPUT
        {
            public int dx; public int dy; public uint mouseData; public uint dwFlags; public uint time; public IntPtr dwExtraInfo;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct KEYBDINPUT
        {
            public ushort wVk; public ushort wScan; public uint dwFlags; public uint time; public IntPtr dwExtraInfo;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct HARDWAREINPUT
        {
            public uint uMsg; public ushort wParamL; public ushort wParamH;
        }

        [DllImport("shcore.dll")] private static extern int SetProcessDpiAwareness(int value);
        [DllImport("user32.dll")] private static extern bool SetProcessDPIAware();
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr hWnd, StringBuilder text, int max);
        [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
        [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hWnd);
        [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
        [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(POINT pt);
        [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr hWnd, uint gaFlags);
        [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int vKey);
        [DllImport("user32.dll")] public static extern uint MapVirtualKey(uint uCode, uint uMapType);
        [DllImport("user32.dll", SetLastError = true)] public static extern uint SendInput(uint nInputs, INPUT[] pInputs, int cbSize);
        [DllImport("user32.dll")] public static extern bool SetCursorPos(int X, int Y);
        [DllImport("user32.dll")] public static extern bool DestroyIcon(IntPtr hIcon);

        public static void EnableDpiAwareness()
        {
            try { SetProcessDpiAwareness(2); }
            catch { try { SetProcessDPIAware(); } catch { } }
        }

        public static int InputStructSize() { return Marshal.SizeOf(typeof(INPUT)); }
        public static bool IsKeyDown(int vk) { return (GetAsyncKeyState(vk) & 0x8000) != 0; }

        public static string GetTitle(IntPtr h)
        {
            if (h == IntPtr.Zero) return "";
            var sb = new StringBuilder(1024);
            GetWindowText(h, sb, 1024);
            return sb.ToString();
        }

        public static IntPtr GetRootWindowAt(int x, int y)
        {
            var pt = new POINT { X = x, Y = y };
            IntPtr h = WindowFromPoint(pt);
            if (h == IntPtr.Zero) return IntPtr.Zero;
            IntPtr root = GetAncestor(h, GA_ROOT);
            return root != IntPtr.Zero ? root : h;
        }

        public static void BringToFront(IntPtr h)
        {
            if (h == IntPtr.Zero) return;
            if (IsIconic(h)) ShowWindow(h, SW_RESTORE);
            SetForegroundWindow(h);
        }

        public static uint PressKey(ushort vk)
        {
            bool ext = (vk >= 0x21 && vk <= 0x28);
            ushort scan = (ushort)MapVirtualKey(vk, 0);
            uint downFlags = ext ? KEYEVENTF_EXTENDEDKEY : 0u;
            uint upFlags = downFlags | KEYEVENTF_KEYUP;
            var down = new INPUT[1];
            down[0].type = INPUT_KEYBOARD; down[0].U.ki.wVk = vk; down[0].U.ki.wScan = scan; down[0].U.ki.dwFlags = downFlags;
            var up = new INPUT[1];
            up[0].type = INPUT_KEYBOARD; up[0].U.ki.wVk = vk; up[0].U.ki.wScan = scan; up[0].U.ki.dwFlags = upFlags;
            uint r1 = SendInput(1, down, Marshal.SizeOf(typeof(INPUT)));
            Thread.Sleep(40);
            uint r2 = SendInput(1, up, Marshal.SizeOf(typeof(INPUT)));
            return (r1 > 0 && r2 > 0) ? 1u : 0u;
        }

        public static uint WheelDownAt(int x, int y)
        {
            SetCursorPos(x, y); Thread.Sleep(25);
            var inp = new INPUT[1];
            inp[0].type = INPUT_MOUSE; inp[0].U.mi.dwFlags = MOUSEEVENTF_WHEEL; inp[0].U.mi.mouseData = unchecked((uint)(-120));
            return SendInput(1, inp, Marshal.SizeOf(typeof(INPUT)));
        }

        public static uint LeftClickAt(int x, int y)
        {
            SetCursorPos(x, y); Thread.Sleep(25);
            var down = new INPUT[1]; down[0].type = INPUT_MOUSE; down[0].U.mi.dwFlags = MOUSEEVENTF_LEFTDOWN;
            var up = new INPUT[1]; up[0].type = INPUT_MOUSE; up[0].U.mi.dwFlags = MOUSEEVENTF_LEFTUP;
            uint r1 = SendInput(1, down, Marshal.SizeOf(typeof(INPUT)));
            Thread.Sleep(35);
            uint r2 = SendInput(1, up, Marshal.SizeOf(typeof(INPUT)));
            return (r1 > 0 && r2 > 0) ? 1u : 0u;
        }
    }

    public struct DiffResult { public double Mad; public int ChangedCells; public int ShiftX; public int ShiftY; }

    public static class SlideComparer
    {
        public const int GW = 64;
        public const int GH = 48;

        public static byte[] ExtractSignature(Bitmap src)
        {
            using (var small = new Bitmap(GW, GH, PixelFormat.Format24bppRgb))
            {
                using (var g = Graphics.FromImage(small))
                {
                    g.InterpolationMode = InterpolationMode.Bilinear;
                    g.DrawImage(src, 0, 0, GW, GH);
                }
                var rect = new Rectangle(0, 0, GW, GH);
                var data = small.LockBits(rect, ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
                try
                {
                    byte[] sig = new byte[GW * GH * 3];
                    int stride = data.Stride;
                    byte[] row = new byte[GW * 3];
                    for (int y = 0; y < GH; y++)
                    {
                        Marshal.Copy(IntPtr.Add(data.Scan0, y * stride), row, 0, GW * 3);
                        Buffer.BlockCopy(row, 0, sig, y * GW * 3, GW * 3);
                    }
                    return sig;
                }
                finally { small.UnlockBits(data); }
            }
        }

        public static double RawMad(byte[] a, byte[] b)
        {
            if (a == null || b == null || a.Length != b.Length) return 255.0;
            long sum = 0;
            for (int i = 0; i < a.Length; i++) { int d = a[i] - b[i]; sum += (d < 0 ? -d : d); }
            return (double)sum / a.Length;
        }

        private static double CoarseShiftMad(byte[] a, byte[] b, int ox, int oy)
        {
            long sum = 0; int cnt = 0;
            for (int y = 5; y < GH - 5; y += 2)
            {
                int by = y + oy;
                for (int x = 5; x < GW - 5; x += 2)
                {
                    int bx = x + ox;
                    int ia = (y * GW + x) * 3, ib = (by * GW + bx) * 3;
                    int d0 = a[ia] - b[ib]; if (d0 < 0) d0 = -d0;
                    int d1 = a[ia + 1] - b[ib + 1]; if (d1 < 0) d1 = -d1;
                    int d2 = a[ia + 2] - b[ib + 2]; if (d2 < 0) d2 = -d2;
                    sum += d0 + d1 + d2; cnt += 3;
                }
            }
            return (double)sum / Math.Max(1, cnt);
        }

        public static DiffResult AlignedDiff(byte[] a, byte[] b, int pixelTol)
        {
            if (a == null || b == null || a.Length != b.Length)
                return new DiffResult { Mad = 255.0, ChangedCells = GW * GH };

            int bestOx = 0, bestOy = 0; double bestCoarse = double.MaxValue;
            for (int oy = -4; oy <= 4; oy += 2)
                for (int ox = -4; ox <= 4; ox += 2) { double m = CoarseShiftMad(a, b, ox, oy); if (m < bestCoarse) { bestCoarse = m; bestOx = ox; bestOy = oy; } }

            int optOx = bestOx, optOy = bestOy;
            for (int oy = Math.Max(-4, bestOy - 1); oy <= Math.Min(4, bestOy + 1); oy++)
                for (int ox = Math.Max(-4, bestOx - 1); ox <= Math.Min(4, bestOx + 1); ox++) { double m = CoarseShiftMad(a, b, ox, oy); if (m < bestCoarse) { bestCoarse = m; optOx = ox; optOy = oy; } }

            double sum = 0; int changed = 0; int interior = 0;
            for (int y = 5; y < GH - 5; y++)
            {
                for (int x = 5; x < GW - 5; x++)
                {
                    int idx = (y * GW + x) * 3;
                    int c0 = a[idx], c1 = a[idx + 1], c2 = a[idx + 2];
                    double best = 255.0;
                    for (int dy = -1; dy <= 1; dy++)
                    {
                        int row = (y + optOy + dy) * GW;
                        for (int dx = -1; dx <= 1; dx++)
                        {
                            int j = (row + x + optOx + dx) * 3;
                            int d0 = c0 - b[j]; if (d0 < 0) d0 = -d0;
                            int d1 = c1 - b[j + 1]; if (d1 < 0) d1 = -d1;
                            int d2 = c2 - b[j + 2]; if (d2 < 0) d2 = -d2;
                            double d = (d0 + d1 + d2) / 3.0;
                            if (d < best) { best = d; if (best < 4.0) break; }
                        }
                        if (best < 4.0) break;
                    }
                    sum += best; if (best > pixelTol) changed++; interior++;
                }
            }
            return new DiffResult { Mad = sum / Math.Max(1, interior), ChangedCells = changed, ShiftX = optOx, ShiftY = optOy };
        }

        public static bool IsDuplicate(byte[] a, byte[] b)
        {
            var d = AlignedDiff(a, b, 18);
            return (d.Mad <= 2.2 && d.ChangedCells <= 140) || (d.Mad <= 4.2 && d.ChangedCells <= 65);
        }

        public static bool IsChangedPage(byte[] a, byte[] b)
        {
            var d = AlignedDiff(a, b, 14);
            return (d.Mad >= 0.55 || d.ChangedCells >= 8);
        }
    }

    public enum QualityTier
    {
        Standard = 0, // JPEG 88 (compact)
        High = 1,     // JPEG 94 (balanced)
        Ultra = 2,    // JPEG 98 (razor sharp)
        Lossless = 3  // PNG + PDF FlateDecode (bit-exact lossless)
    }

    public static class ImageHelper
    {
        private static ImageCodecInfo _jpgCodec;
        private static ImageCodecInfo GetJpgCodec()
        {
            if (_jpgCodec != null) return _jpgCodec;
            foreach (var c in ImageCodecInfo.GetImageEncoders())
                if (c.FormatID == ImageFormat.Jpeg.Guid) { _jpgCodec = c; return c; }
            return null;
        }

        public static Bitmap CaptureRect(Rectangle r)
        {
            var bmp = new Bitmap(r.Width, r.Height, PixelFormat.Format24bppRgb);
            using (var g = Graphics.FromImage(bmp))
                g.CopyFromScreen(r.Left, r.Top, 0, 0, r.Size, CopyPixelOperation.SourceCopy);
            return bmp;
        }

        public static string SaveSlide(Bitmap bmp, string dir, int seq, QualityTier tier)
        {
            Directory.CreateDirectory(dir);
            if (tier == QualityTier.Lossless)
            {
                string pngPath = Path.Combine(dir, string.Format("page_{0:D4}.png", seq));
                bmp.Save(pngPath, ImageFormat.Png);
                return pngPath;
            }
            long q = (tier == QualityTier.Standard) ? 88L : (tier == QualityTier.High ? 94L : 98L);
            string jpgPath = Path.Combine(dir, string.Format("page_{0:D4}.jpg", seq));
            var codec = GetJpgCodec();
            if (codec == null) { bmp.Save(jpgPath, ImageFormat.Jpeg); return jpgPath; }
            using (var ep = new EncoderParameters(1))
            {
                ep.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, q);
                bmp.Save(jpgPath, codec, ep);
            }
            return jpgPath;
        }

        // Convert any image (PNG/BMP) to RFC-1950 Zlib compressed RGB24 bytes for lossless PDF /FlateDecode
        public static byte[] EncodeLosslessRgbZlib(string imagePath, out int width, out int height)
        {
            using (var src = new Bitmap(imagePath))
            {
                width = src.Width;
                height = src.Height;
                using (var rgb = (src.PixelFormat == PixelFormat.Format24bppRgb) ? null : new Bitmap(width, height, PixelFormat.Format24bppRgb))
                {
                    Bitmap target = rgb ?? src;
                    if (rgb != null)
                    {
                        using (var g = Graphics.FromImage(rgb)) g.DrawImage(src, 0, 0, width, height);
                    }

                    byte[] rawRgb = new byte[width * height * 3];
                    var rect = new Rectangle(0, 0, width, height);
                    var data = target.LockBits(rect, ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
                    try
                    {
                        int stride = data.Stride;
                        int rowBytes = width * 3;
                        byte[] line = new byte[rowBytes];
                        for (int y = 0; y < height; y++)
                        {
                            Marshal.Copy(IntPtr.Add(data.Scan0, y * stride), line, 0, rowBytes);
                            int dstBase = y * rowBytes;
                            // GDI+ 24bppRgb is stored B-G-R; PDF DeviceRGB expects R-G-B
                            for (int x = 0; x < rowBytes; x += 3)
                            {
                                rawRgb[dstBase + x] = line[x + 2];
                                rawRgb[dstBase + x + 1] = line[x + 1];
                                rawRgb[dstBase + x + 2] = line[x];
                            }
                        }
                    }
                    finally { target.UnlockBits(data); }

                    // Compute Adler-32
                    uint s1 = 1, s2 = 0;
                    const uint MOD = 65521;
                    for (int i = 0; i < rawRgb.Length; i++)
                    {
                        s1 += rawRgb[i]; if (s1 >= MOD) s1 -= MOD;
                        s2 += s1; if (s2 >= MOD) s2 -= MOD;
                    }
                    uint adler = (s2 << 16) | s1;

                    using (var ms = new MemoryStream())
                    {
                        // Zlib header (CMF=0x78, FLG=0x9C)
                        ms.WriteByte(0x78);
                        ms.WriteByte(0x9C);
                        using (var ds = new DeflateStream(ms, CompressionMode.Compress, true))
                        {
                            ds.Write(rawRgb, 0, rawRgb.Length);
                        }
                        // Big-endian Adler-32 trailer
                        ms.WriteByte((byte)((adler >> 24) & 0xFF));
                        ms.WriteByte((byte)((adler >> 16) & 0xFF));
                        ms.WriteByte((byte)((adler >> 8) & 0xFF));
                        ms.WriteByte((byte)(adler & 0xFF));
                        return ms.ToArray();
                    }
                }
            }
        }
    }

    public class CapturedPage
    {
        public string FilePath;
        public int Width;
        public int Height;
        public byte[] Signature;
    }

    public class CatalogSession
    {
        public string Id;
        public string FolderPath;
        public string Title;
        public DateTime CreatedAt;
        public int PageCount;
        public long CacheBytes;
        public string ExportedPdfPath;
        public string QualityLabel;
        public bool CacheCleared;
        public List<string> PageFiles = new List<string>();
    }

    public static class SessionStore
    {
        private const string MetaFileName = "session.meta";
        private static readonly object MetaLock = new object();

        public static void SaveMeta(CatalogSession s)
        {
            if (string.IsNullOrEmpty(s.FolderPath)) return;
            lock (MetaLock)
            {
                Directory.CreateDirectory(s.FolderPath);
                var sb = new StringBuilder();
                sb.AppendLine("TITLE=" + (s.Title ?? "课件").Replace("\r", "").Replace("\n", ""));
                sb.AppendLine("CREATED=" + s.CreatedAt.ToString("o", CultureInfo.InvariantCulture));
                sb.AppendLine("EXPORTED=" + (s.ExportedPdfPath ?? "").Replace("\r", "").Replace("\n", ""));
                sb.AppendLine("QUALITY=" + (s.QualityLabel ?? "超清"));
                sb.AppendLine("CLEARED=" + (s.CacheCleared ? "1" : "0"));
                sb.AppendLine("PAGECOUNT=" + s.PageCount);
                if (s.PageFiles != null)
                {
                    foreach (var f in s.PageFiles)
                        sb.AppendLine("FILE=" + Path.GetFileName(f));
                }
                string metaPath = Path.Combine(s.FolderPath, MetaFileName);
                string tmpPath = metaPath + ".tmp";
                File.WriteAllText(tmpPath, sb.ToString(), new UTF8Encoding(true));
                File.Copy(tmpPath, metaPath, true);
                try { File.Delete(tmpPath); } catch { }
            }
        }

        public static long MeasureCacheBytes(string folder)
        {
            if (!Directory.Exists(folder)) return 0;
            long total = 0;
            foreach (var f in Directory.GetFiles(folder, "*", SearchOption.AllDirectories))
            {
                string ext = Path.GetExtension(f).ToLowerInvariant();
                if (ext == ".jpg" || ext == ".jpeg" || ext == ".png" || ext == ".bmp" || ext == ".tmp")
                    total += new FileInfo(f).Length;
            }
            return total;
        }

        public static long MeasureTotalDiskBytes(string capturesRoot, out int dirCount, out int fileCount)
        {
            dirCount = 0;
            fileCount = 0;
            if (!Directory.Exists(capturesRoot)) return 0;
            long total = 0;
            try
            {
                dirCount = Directory.GetDirectories(capturesRoot).Length;
                foreach (var f in Directory.GetFiles(capturesRoot, "*", SearchOption.AllDirectories))
                {
                    fileCount++;
                    try { total += new FileInfo(f).Length; } catch { }
                }
            }
            catch { }
            return total;
        }

        public static int PruneEmptyOrphans(string capturesRoot, string activeFolderToKeep, Func<string, bool> isInFlight)
        {
            if (!Directory.Exists(capturesRoot)) return 0;
            int pruned = 0;
            foreach (var dir in Directory.GetDirectories(capturesRoot))
            {
                if (!string.IsNullOrEmpty(activeFolderToKeep) &&
                    string.Equals(dir, activeFolderToKeep, StringComparison.OrdinalIgnoreCase))
                    continue;

                string id = Path.GetFileName(dir);
                if (isInFlight != null && isInFlight(id)) continue;

                bool hasImages = false;
                bool hasExportedRecord = false;
                try
                {
                    foreach (var f in Directory.GetFiles(dir))
                    {
                        string ext = Path.GetExtension(f).ToLowerInvariant();
                        if (ext == ".jpg" || ext == ".jpeg" || ext == ".png") { hasImages = true; break; }
                    }
                    if (!hasImages)
                    {
                        string metaPath = Path.Combine(dir, MetaFileName);
                        if (File.Exists(metaPath))
                        {
                            foreach (var line in File.ReadAllLines(metaPath, Encoding.UTF8))
                            {
                                if (line.StartsWith("EXPORTED=", StringComparison.Ordinal) && line.Length > 9)
                                {
                                    hasExportedRecord = true;
                                    break;
                                }
                            }
                        }
                    }
                    if (!hasImages && !hasExportedRecord)
                    {
                        foreach (var f in Directory.GetFiles(dir, "*", SearchOption.AllDirectories))
                        {
                            try { File.SetAttributes(f, FileAttributes.Normal); } catch { }
                        }
                        Directory.Delete(dir, true);
                        pruned++;
                    }
                }
                catch { }
            }
            return pruned;
        }

        public static bool HardDeleteFolder(string folderPath, out long freedBytes, out string errorMsg)
        {
            freedBytes = 0;
            errorMsg = "";
            if (string.IsNullOrEmpty(folderPath) || !Directory.Exists(folderPath)) return true;

            try
            {
                foreach (var f in Directory.GetFiles(folderPath, "*", SearchOption.AllDirectories))
                {
                    try
                    {
                        var fi = new FileInfo(f);
                        freedBytes += fi.Length;
                        fi.Attributes = FileAttributes.Normal;
                    }
                    catch { }
                }
                Directory.Delete(folderPath, true);
            }
            catch
            {
                // Retry once after releasing any finalized GDI+ stream/bitmap handles
                GC.Collect();
                GC.WaitForPendingFinalizers();
                Thread.Sleep(45);
                try
                {
                    if (Directory.Exists(folderPath)) Directory.Delete(folderPath, true);
                }
                catch (Exception ex2)
                {
                    errorMsg = ex2.Message;
                    return false;
                }
            }
            if (Directory.Exists(folderPath))
            {
                errorMsg = "文件夹仍被占用，未能完全移除";
                return false;
            }
            return true;
        }

        public static List<CatalogSession> LoadAll(string capturesRoot, string activeFolderToKeep)
        {
            var result = new List<CatalogSession>();
            if (!Directory.Exists(capturesRoot)) return result;

            foreach (var dir in Directory.GetDirectories(capturesRoot))
            {
                string metaPath = Path.Combine(dir, MetaFileName);
                var s = new CatalogSession
                {
                    Id = Path.GetFileName(dir),
                    FolderPath = dir,
                    Title = Path.GetFileName(dir),
                    CreatedAt = Directory.GetCreationTime(dir),
                    QualityLabel = "高清",
                    ExportedPdfPath = ""
                };

                var listedFiles = new List<string>();
                int recordedCount = 0;
                lock (MetaLock)
                {
                    if (File.Exists(metaPath))
                    {
                        try
                        {
                            foreach (var line in File.ReadAllLines(metaPath, Encoding.UTF8))
                            {
                                int eq = line.IndexOf('=');
                                if (eq <= 0) continue;
                                string k = line.Substring(0, eq);
                                string v = line.Substring(eq + 1);
                                if (k == "TITLE" && !string.IsNullOrEmpty(v)) s.Title = v;
                                else if (k == "CREATED") { DateTime dt; if (DateTime.TryParse(v, CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out dt)) s.CreatedAt = dt; }
                                else if (k == "EXPORTED") s.ExportedPdfPath = v;
                                else if (k == "QUALITY" && !string.IsNullOrEmpty(v)) s.QualityLabel = v;
                                else if (k == "CLEARED") s.CacheCleared = (v == "1");
                                else if (k == "PAGECOUNT") { int.TryParse(v, out recordedCount); }
                                else if (k == "FILE" && !string.IsNullOrEmpty(v))
                                {
                                    string fp = Path.Combine(dir, v);
                                    if (File.Exists(fp)) listedFiles.Add(fp);
                                }
                            }
                        }
                        catch { }
                    }
                }

                // Always include any freshly saved disk images (for bridge sessions or legacy folders without complete session.meta)
                if (!s.CacheCleared)
                {
                    var diskFiles = new List<string>();
                    foreach (var f in Directory.GetFiles(dir))
                    {
                        string ext = Path.GetExtension(f).ToLowerInvariant();
                        if (ext == ".jpg" || ext == ".jpeg" || ext == ".png") diskFiles.Add(f);
                    }
                    diskFiles.Sort(StringComparer.OrdinalIgnoreCase);
                    if (listedFiles.Count == 0 || (s.Id.StartsWith("run_bg_", StringComparison.OrdinalIgnoreCase) && diskFiles.Count > listedFiles.Count))
                        listedFiles = diskFiles;
                }

                s.PageFiles = listedFiles;
                s.CacheBytes = MeasureCacheBytes(dir);
                s.PageCount = listedFiles.Count > 0 ? listedFiles.Count : recordedCount;

                // Clean up stale empty orphan folders (protect active session and recently started in-flight bridge sessions)
                bool isFreshDir = false;
                try { isFreshDir = (DateTime.Now - Directory.GetCreationTime(dir)).TotalMinutes < 2.0; } catch { }
                if (s.PageCount == 0 && string.IsNullOrEmpty(s.ExportedPdfPath) && !isFreshDir &&
                    !string.Equals(dir, activeFolderToKeep, StringComparison.OrdinalIgnoreCase))
                {
                    try { Directory.Delete(dir, true); } catch { }
                    continue;
                }

                if (s.PageCount > 0 || !string.IsNullOrEmpty(s.ExportedPdfPath))
                    result.Add(s);
            }

            result.Sort((a, b) => b.CreatedAt.CompareTo(a.CreatedAt));
            return result;
        }

        public static long ClearImageCache(CatalogSession s)
        {
            long freed = 0;
            if (Directory.Exists(s.FolderPath))
            {
                foreach (var f in Directory.GetFiles(s.FolderPath, "*", SearchOption.AllDirectories))
                {
                    string ext = Path.GetExtension(f).ToLowerInvariant();
                    if (ext == ".jpg" || ext == ".jpeg" || ext == ".png" || ext == ".bmp" || ext == ".tmp")
                    {
                        try
                        {
                            var fi = new FileInfo(f);
                            freed += fi.Length;
                            fi.Attributes = FileAttributes.Normal;
                            File.Delete(f);
                        }
                        catch { }
                    }
                }
            }
            s.PageFiles.Clear();
            s.CacheBytes = MeasureCacheBytes(s.FolderPath);
            s.CacheCleared = true;
            SaveMeta(s);
            return freed;
        }
    }

    public static class PdfBuilder
    {
        private static void WriteAscii(Stream s, string text) { byte[] b = Encoding.ASCII.GetBytes(text); s.Write(b, 0, b.Length); }

        public static long BuildFromFiles(List<string> imagePaths, string outputPath)
        {
            if (imagePaths == null || imagePaths.Count == 0)
                throw new InvalidOperationException("没有可导出的页面。");

            int count = imagePaths.Count;
            long[] offsets = new long[3 + count * 3];

            using (var fs = new FileStream(outputPath, FileMode.Create, FileAccess.Write, FileShare.None))
            {
                WriteAscii(fs, "%PDF-1.4\n");
                offsets[1] = fs.Position;
                WriteAscii(fs, "1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n");

                var kids = new StringBuilder();
                for (int i = 0; i < count; i++) { if (i > 0) kids.Append(' '); kids.Append(3 + i * 3).Append(" 0 R"); }
                offsets[2] = fs.Position;
                WriteAscii(fs, string.Format(CultureInfo.InvariantCulture, "2 0 obj\n<< /Type /Pages /Count {0} /Kids [{1}] >>\nendobj\n", count, kids.ToString()));

                for (int i = 0; i < count; i++)
                {
                    string path = imagePaths[i];
                    int id = 3 + i * 3;
                    string ext = Path.GetExtension(path).ToLowerInvariant();
                    int w, h;
                    byte[] streamBytes;
                    string filter;

                    if (ext == ".jpg" || ext == ".jpeg")
                    {
                        streamBytes = File.ReadAllBytes(path);
                        using (var ms = new MemoryStream(streamBytes))
                        using (var img = Image.FromStream(ms, false, false))
                        {
                            w = img.Width; h = img.Height;
                        }
                        filter = "/DCTDecode";
                    }
                    else
                    {
                        streamBytes = ImageHelper.EncodeLosslessRgbZlib(path, out w, out h);
                        filter = "/FlateDecode";
                    }

                    string hStr = (960.0 * h / Math.Max(1, w)).ToString("0.000", CultureInfo.InvariantCulture);
                    string cmd = "q\n960 0 0 " + hStr + " 0 0 cm\n/I Do\nQ\n";

                    offsets[id] = fs.Position;
                    WriteAscii(fs, string.Format(CultureInfo.InvariantCulture,
                        "{0} 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 960 {1}] /Resources << /XObject << /I {2} 0 R >> >> /Contents {3} 0 R >>\nendobj\n",
                        id, hStr, id + 2, id + 1));

                    offsets[id + 1] = fs.Position;
                    WriteAscii(fs, string.Format(CultureInfo.InvariantCulture,
                        "{0} 0 obj\n<< /Length {1} >>\nstream\n{2}endstream\nendobj\n",
                        id + 1, cmd.Length, cmd));

                    offsets[id + 2] = fs.Position;
                    WriteAscii(fs, string.Format(CultureInfo.InvariantCulture,
                        "{0} 0 obj\n<< /Type /XObject /Subtype /Image /Width {1} /Height {2} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter {3} /Length {4} >>\nstream\n",
                        id + 2, w, h, filter, streamBytes.Length));
                    fs.Write(streamBytes, 0, streamBytes.Length);
                    WriteAscii(fs, "\nendstream\nendobj\n");
                }

                long startXref = fs.Position;
                WriteAscii(fs, string.Format(CultureInfo.InvariantCulture, "xref\n0 {0}\n0000000000 65535 f \n", offsets.Length));
                for (int n = 1; n < offsets.Length; n++)
                    WriteAscii(fs, offsets[n].ToString("D10", CultureInfo.InvariantCulture) + " 00000 n \n");
                WriteAscii(fs, string.Format(CultureInfo.InvariantCulture,
                    "trailer\n<< /Size {0} /Root 1 0 R >>\nstartxref\n{1}\n%%EOF\n",
                    offsets.Length, startXref));
                return fs.Length;
            }
        }

        public static List<CapturedPage> ImportJpegsFromPdf(string pdfPath, string destDir)
        {
            Directory.CreateDirectory(destDir);
            byte[] data = File.ReadAllBytes(pdfPath);
            string latin = Encoding.GetEncoding("iso-8859-1").GetString(data);
            var rx = new Regex(@"<<[^>]*?/Filter\s*/DCTDecode[^>]*?>>\s*stream\r?\n", RegexOptions.Singleline);
            var rxLen = new Regex(@"/Length\s+(\d+)");
            var list = new List<CapturedPage>();
            int idx = 0;

            foreach (Match m in rx.Matches(latin))
            {
                var lm = rxLen.Match(m.Value); if (!lm.Success) continue;
                int len = int.Parse(lm.Groups[1].Value, CultureInfo.InvariantCulture);
                int start = m.Index + m.Length;
                if (start + len > data.Length || len < 4) continue;
                if (data[start] != 0xFF || data[start + 1] != 0xD8) continue;

                idx++;
                string outFile = Path.Combine(destDir, string.Format("imp_{0:D4}.jpg", idx));
                byte[] jpg = new byte[len];
                Buffer.BlockCopy(data, start, jpg, 0, len);
                File.WriteAllBytes(outFile, jpg);

                using (var ms = new MemoryStream(jpg))
                using (var img = new Bitmap(ms))
                    list.Add(new CapturedPage { FilePath = outFile, Width = img.Width, Height = img.Height, Signature = SlideComparer.ExtractSignature(img) });
            }
            return list;
        }
    }

    public static class AuditHelper
    {
        public static List<int> DeduplicatePages(List<CapturedPage> pages)
        {
            var removed = new List<int>(); int i = 1; int origIndex = 2;
            while (i < pages.Count)
            {
                bool isDup = false;
                for (int back = 1; back <= 2 && i - back >= 0; back++)
                    if (SlideComparer.IsDuplicate(pages[i].Signature, pages[i - back].Signature)) { isDup = true; break; }
                if (isDup) { removed.Add(origIndex); pages.RemoveAt(i); }
                else i++;
                origIndex++;
            }
            return removed;
        }

        public static int FindAuditMatch(List<CapturedPage> pages, byte[] curSig, int cursor)
        {
            if (pages.Count == 0) return -1;
            int fEnd = Math.Min(pages.Count - 1, cursor + 14);
            for (int i = Math.Max(0, cursor); i <= fEnd; i++)
                if (SlideComparer.IsDuplicate(curSig, pages[i].Signature)) return i;
            int bStart = Math.Max(0, cursor - 2);
            int bEnd = Math.Min(pages.Count - 1, cursor - 1);
            for (int i = bStart; i <= bEnd; i++)
                if (SlideComparer.IsDuplicate(curSig, pages[i].Signature)) return i;
            for (int i = 0; i < pages.Count; i++)
            {
                var d = SlideComparer.AlignedDiff(curSig, pages[i].Signature, 18);
                if (d.Mad <= 2.0 && d.ChangedCells <= 70) return i;
            }
            return -1;
        }
    }

    public class ScreenPickerForm : Form
    {
        public Rectangle SelectedRect { get; private set; }
        public Point SelectedPoint { get; private set; }
        public bool Confirmed { get; private set; }
        private readonly bool _pointMode; private readonly string _hint; private bool _dragging; private Point _start; private Point _curr;

        public ScreenPickerForm(bool pointMode, string hint)
        {
            _pointMode = pointMode; _hint = hint;
            this.FormBorderStyle = FormBorderStyle.None; this.ShowInTaskbar = false; this.TopMost = true;
            this.StartPosition = FormStartPosition.Manual; this.Bounds = SystemInformation.VirtualScreen;
            this.BackColor = Color.FromArgb(12, 24, 34); this.Opacity = 0.34; this.Cursor = Cursors.Cross;
            this.DoubleBuffered = true; this.KeyPreview = true;
        }
        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Escape) { Confirmed = false; this.DialogResult = DialogResult.Cancel; this.Close(); }
            base.OnKeyDown(e);
        }
        protected override void OnMouseDown(MouseEventArgs e)
        {
            if (e.Button == MouseButtons.Right) { Confirmed = false; this.DialogResult = DialogResult.Cancel; this.Close(); return; }
            if (e.Button != MouseButtons.Left) return;
            Point screenPt = this.PointToScreen(e.Location);
            if (_pointMode) { SelectedPoint = screenPt; Confirmed = true; this.DialogResult = DialogResult.OK; this.Close(); return; }
            _dragging = true; _start = e.Location; _curr = e.Location; this.Invalidate();
        }
        protected override void OnMouseMove(MouseEventArgs e) { if (_dragging) { _curr = e.Location; this.Invalidate(); } }
        protected override void OnMouseUp(MouseEventArgs e)
        {
            if (!_dragging || e.Button != MouseButtons.Left) return;
            _dragging = false; _curr = e.Location;
            int x = Math.Min(_start.X, _curr.X), y = Math.Min(_start.Y, _curr.Y);
            int w = Math.Abs(_curr.X - _start.X), h = Math.Abs(_curr.Y - _start.Y);
            if (w >= 80 && h >= 60) { Point tl = this.PointToScreen(new Point(x, y)); SelectedRect = new Rectangle(tl.X, tl.Y, w, h); Confirmed = true; this.DialogResult = DialogResult.OK; this.Close(); }
            else this.Invalidate();
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            var g = e.Graphics;
            using (var bg = new SolidBrush(Color.FromArgb(220, 8, 50, 62)))
            using (var font = new Font("Microsoft YaHei", 13f, FontStyle.Bold))
            {
                var sz = g.MeasureString(_hint, font);
                float bx = (Screen.PrimaryScreen.Bounds.Width - sz.Width) / 2f - this.Left;
                float by = 28f;
                g.FillRectangle(bg, bx - 18, by - 10, sz.Width + 36, sz.Height + 20);
                g.DrawString(_hint, font, Brushes.White, bx, by);
            }
            if (_dragging)
            {
                int x = Math.Min(_start.X, _curr.X), y = Math.Min(_start.Y, _curr.Y);
                int w = Math.Abs(_curr.X - _start.X), h = Math.Abs(_curr.Y - _start.Y);
                if (w > 2 && h > 2)
                {
                    using (var fill = new SolidBrush(Color.FromArgb(60, 0, 230, 180)))
                    using (var pen = new Pen(Color.FromArgb(0, 255, 200), 3f))
                    using (var font = new Font("Microsoft YaHei", 11f, FontStyle.Bold))
                    {
                        g.FillRectangle(fill, x, y, w, h);
                        g.DrawRectangle(pen, x, y, w, h);
                        g.DrawString(w + " x " + h + " px", font, Brushes.Yellow, x + 8, Math.Max(4, y - 26));
                    }
                }
            }
        }
    }

    public class PreviewCanvas : Control
    {
        public Bitmap CurrentImage;
        public bool ActualSize;
        public Point PanOffset;
        private bool _panning;
        private Point _panStart;
        private Point _panOrigin;

        public PreviewCanvas()
        {
            this.DoubleBuffered = true;
            this.SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            this.BackColor = Color.FromArgb(26, 33, 42);
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            if (ActualSize && e.Button == MouseButtons.Left)
            {
                _panning = true;
                _panStart = e.Location;
                _panOrigin = PanOffset;
                this.Cursor = Cursors.SizeAll;
            }
            base.OnMouseDown(e);
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            if (_panning && ActualSize)
            {
                PanOffset = new Point(_panOrigin.X + (e.X - _panStart.X), _panOrigin.Y + (e.Y - _panStart.Y));
                this.Invalidate();
            }
            base.OnMouseMove(e);
        }

        protected override void OnMouseUp(MouseEventArgs e)
        {
            if (_panning)
            {
                _panning = false;
                this.Cursor = ActualSize ? Cursors.Hand : Cursors.Default;
            }
            base.OnMouseUp(e);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            var g = e.Graphics;
            g.Clear(this.BackColor);
            if (CurrentImage == null) return;

            int cw = Math.Max(1, this.ClientSize.Width);
            int ch = Math.Max(1, this.ClientSize.Height);
            int iw = CurrentImage.Width;
            int ih = CurrentImage.Height;

            Rectangle dest;
            if (ActualSize)
            {
                int x = (cw - iw) / 2 + PanOffset.X;
                int y = (ch - ih) / 2 + PanOffset.Y;
                dest = new Rectangle(x, y, iw, ih);
                g.InterpolationMode = InterpolationMode.NearestNeighbor;
            }
            else
            {
                int pad = 22;
                double scale = Math.Min((double)(cw - pad * 2) / iw, (double)(ch - pad * 2) / ih);
                if (scale <= 0) scale = 1.0;
                int dw = Math.Max(1, (int)Math.Round(iw * scale));
                int dh = Math.Max(1, (int)Math.Round(ih * scale));
                dest = new Rectangle((cw - dw) / 2, (ch - dh) / 2, dw, dh);
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.SmoothingMode = SmoothingMode.HighQuality;
            }

            // Soft paper shadow like a real PDF viewer
            using (var shadow = new SolidBrush(Color.FromArgb(95, 0, 0, 0)))
                g.FillRectangle(shadow, dest.X + 6, dest.Y + 8, dest.Width, dest.Height);

            g.DrawImage(CurrentImage, dest);

            using (var border = new Pen(Color.FromArgb(90, 140, 165), 1))
                g.DrawRectangle(border, dest.X - 1, dest.Y - 1, dest.Width + 1, dest.Height + 1);
        }
    }

    // Zero-disk-cache instant on-demand PDF previewer (loads only 1 page in RAM at a time)
    public class SlidePreviewForm : Form
    {
        private readonly List<string> _files;
        private readonly Action<int> _onDeleteIndex;
        private readonly float _scale;
        private int _index = 0;
        private long _totalBytes = 0;
        private bool _updatingControls = false;

        private PreviewCanvas _canvas;
        private Label _lblMeta;
        private Button _btnPrev, _btnNext, _btnZoom, _btnDel, _btnClose;
        private NumericUpDown _numPage;
        private TrackBar _slider;

        private int S(int px) { return (int)Math.Round(px * _scale); }

        public SlidePreviewForm(string title, List<string> files, Action<int> onDeleteIndex, float scale)
        {
            _files = new List<string>(files);
            _onDeleteIndex = onDeleteIndex;
            _scale = Math.Max(1.0f, scale);

            foreach (var f in _files)
            {
                try { if (File.Exists(f)) _totalBytes += new FileInfo(f).Length; } catch { }
            }

            this.AutoScaleMode = AutoScaleMode.None;
            this.DoubleBuffered = true;
            this.KeyPreview = true;
            this.TopMost = true;
            this.BackColor = Color.FromArgb(18, 28, 38);
            this.ForeColor = Color.White;
            this.Text = "导出效果预览（零缓存 · 秒开） - " + title;
            this.StartPosition = FormStartPosition.CenterScreen;

            Rectangle wa = Screen.PrimaryScreen.WorkingArea;
            int w = Math.Min(wa.Width - S(80), S(1060));
            int h = Math.Min(wa.Height - S(70), S(780));
            this.Size = new Size(w, h);
            this.MinimumSize = new Size(S(680), S(480));

            BuildPreviewLayout();
            ShowPage(0);
        }

        private Button MakeBtn(string text, int w, Color bg)
        {
            var b = new Button
            {
                Text = text,
                Width = S(w),
                Height = S(28),
                FlatStyle = FlatStyle.Flat,
                BackColor = bg,
                ForeColor = Color.White,
                Font = new Font("Microsoft YaHei", 8.6f, FontStyle.Bold),
                Cursor = Cursors.Hand,
                TabStop = false,
                Margin = new Padding(S(4), S(4), S(4), S(4))
            };
            b.FlatAppearance.BorderSize = 0;
            return b;
        }

        private void BuildPreviewLayout()
        {
            var topBar = new Panel { Dock = DockStyle.Top, Height = S(40), BackColor = Color.FromArgb(14, 24, 34), Padding = new Padding(S(12), S(6), S(12), S(6)) };
            _lblMeta = new Label
            {
                Dock = DockStyle.Fill,
                TextAlign = ContentAlignment.MiddleLeft,
                Font = new Font("Microsoft YaHei", 9.2f, FontStyle.Bold),
                ForeColor = Color.FromArgb(168, 232, 224)
            };
            var topRight = new FlowLayoutPanel { Dock = DockStyle.Right, Width = S(260), FlowDirection = FlowDirection.RightToLeft, WrapContents = false, BackColor = Color.FromArgb(14, 24, 34) };
            _btnClose = MakeBtn("关闭 (Esc)", 84, Color.FromArgb(46, 68, 86));
            _btnClose.Click += (s, e) => this.Close();
            _btnDel = MakeBtn("删除此页", 76, Color.FromArgb(148, 50, 56));
            _btnDel.Visible = (_onDeleteIndex != null);
            _btnDel.Click += (s, e) => DeleteCurrentPage();
            _btnZoom = MakeBtn("100% 原图", 82, Color.FromArgb(24, 108, 138));
            _btnZoom.Click += (s, e) => ToggleZoom();
            topRight.Controls.AddRange(new Control[] { _btnClose, _btnDel, _btnZoom });
            topBar.Controls.Add(_lblMeta);
            topBar.Controls.Add(topRight);

            var bottomBar = new Panel { Dock = DockStyle.Bottom, Height = S(48), BackColor = Color.FromArgb(14, 24, 34), Padding = new Padding(S(10), S(6), S(10), S(6)) };
            var navLeft = new FlowLayoutPanel { Dock = DockStyle.Left, Width = S(268), WrapContents = false, BackColor = Color.FromArgb(14, 24, 34) };
            _btnPrev = MakeBtn("◀ 上一页", 82, Color.FromArgb(44, 67, 86)); _btnPrev.Click += (s, e) => StepPage(-1);
            _btnNext = MakeBtn("下一页 ▶", 82, Color.FromArgb(44, 67, 86)); _btnNext.Click += (s, e) => StepPage(1);
            _numPage = new NumericUpDown
            {
                Minimum = 1,
                Maximum = Math.Max(1, _files.Count),
                Value = 1,
                Width = S(64),
                Font = new Font("Microsoft YaHei", 9.2f),
                Margin = new Padding(S(8), S(5), S(4), S(4))
            };
            _numPage.ValueChanged += (s, e) => { if (!_updatingControls) ShowPage((int)_numPage.Value - 1); };
            navLeft.Controls.AddRange(new Control[] { _btnPrev, _btnNext, _numPage });

            _slider = new TrackBar
            {
                Dock = DockStyle.Fill,
                Minimum = 1,
                Maximum = Math.Max(1, _files.Count),
                Value = 1,
                TickStyle = TickStyle.None,
                BackColor = Color.FromArgb(14, 24, 34),
                TabStop = false
            };
            _slider.Scroll += (s, e) => { if (!_updatingControls) ShowPage(_slider.Value - 1); };

            bottomBar.Controls.Add(_slider);
            bottomBar.Controls.Add(navLeft);

            _canvas = new PreviewCanvas { Dock = DockStyle.Fill };
            _canvas.MouseWheel += (s, e) => StepPage(e.Delta < 0 ? 1 : -1);

            this.Controls.Add(_canvas);
            this.Controls.Add(topBar);
            this.Controls.Add(bottomBar);
        }

        private string FormatSize(long bytes)
        {
            if (bytes < 1048576) return string.Format("{0:0.0} KB", bytes / 1024.0);
            return string.Format("{0:0.1} MB", bytes / 1048576.0);
        }

        private void ToggleZoom()
        {
            _canvas.ActualSize = !_canvas.ActualSize;
            _canvas.PanOffset = Point.Empty;
            _canvas.Cursor = _canvas.ActualSize ? Cursors.Hand : Cursors.Default;
            _btnZoom.Text = _canvas.ActualSize ? "适应窗口" : "100% 原图";
            _btnZoom.BackColor = _canvas.ActualSize ? Color.FromArgb(8, 128, 114) : Color.FromArgb(24, 108, 138);
            _canvas.Invalidate();
        }

        private void StepPage(int delta)
        {
            if (_files.Count == 0) return;
            int next = Math.Max(0, Math.Min(_files.Count - 1, _index + delta));
            if (next != _index) ShowPage(next);
        }

        private void ShowPage(int idx)
        {
            if (_files.Count == 0)
            {
                ReleaseCurrentBitmap();
                _lblMeta.Text = "已无页面可预览";
                _canvas.Invalidate();
                return;
            }
            _index = Math.Max(0, Math.Min(_files.Count - 1, idx));
            string path = _files[_index];

            ReleaseCurrentBitmap();
            long pageBytes = 0;
            try
            {
                if (File.Exists(path))
                {
                    byte[] raw = File.ReadAllBytes(path);
                    pageBytes = raw.Length;
                    using (var ms = new MemoryStream(raw))
                    using (var img = Image.FromStream(ms))
                    {
                        _canvas.CurrentImage = new Bitmap(img);
                    }
                }
            }
            catch { }

            _canvas.PanOffset = Point.Empty;
            _canvas.Invalidate();

            _updatingControls = true;
            _numPage.Maximum = Math.Max(1, _files.Count);
            _numPage.Value = _index + 1;
            _slider.Maximum = Math.Max(1, _files.Count);
            _slider.Value = _index + 1;
            _updatingControls = false;

            _btnPrev.Enabled = (_index > 0);
            _btnNext.Enabled = (_index < _files.Count - 1);

            string dim = (_canvas.CurrentImage != null)
                ? string.Format("{0}×{1} px", _canvas.CurrentImage.Width, _canvas.CurrentImage.Height)
                : "读取失败";
            _lblMeta.Text = string.Format("第 {0} / {1} 页  ｜  {2}  ｜  单页 {3}  ｜  预计 PDF ≈ {4}  （滚轮/方向键翻页，Z 切换原图）",
                _index + 1, _files.Count, dim, FormatSize(pageBytes), FormatSize(_totalBytes));
        }

        private void DeleteCurrentPage()
        {
            if (_files.Count == 0 || _onDeleteIndex == null) return;
            if (MessageBox.Show(this, string.Format("确定删除第 {0} 页？（同步从缓存中移除）", _index + 1),
                "删除此页", MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return;

            int delIdx = _index;
            try { if (File.Exists(_files[delIdx])) _totalBytes = Math.Max(0, _totalBytes - new FileInfo(_files[delIdx]).Length); } catch { }
            ReleaseCurrentBitmap();
            _files.RemoveAt(delIdx);
            _onDeleteIndex(delIdx);

            if (_files.Count == 0) this.Close();
            else ShowPage(Math.Min(delIdx, _files.Count - 1));
        }

        private void ReleaseCurrentBitmap()
        {
            if (_canvas != null && _canvas.CurrentImage != null)
            {
                _canvas.CurrentImage.Dispose();
                _canvas.CurrentImage = null;
            }
        }

        protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
        {
            if (keyData == Keys.Escape) { this.Close(); return true; }
            if (keyData == Keys.Left || keyData == Keys.Up || keyData == Keys.PageUp) { StepPage(-1); return true; }
            if (keyData == Keys.Right || keyData == Keys.Down || keyData == Keys.PageDown || keyData == Keys.Space) { StepPage(1); return true; }
            if (keyData == Keys.Home) { ShowPage(0); return true; }
            if (keyData == Keys.End) { ShowPage(_files.Count - 1); return true; }
            if (keyData == Keys.Z) { ToggleZoom(); return true; }
            return base.ProcessCmdKey(ref msg, keyData);
        }

        protected override void OnFormClosed(FormClosedEventArgs e)
        {
            ReleaseCurrentBitmap();
            base.OnFormClosed(e);
        }
    }

    // Zero-admin loopback HTTP server (127.0.0.1:19527) receiving parallel multi-tab background scans from the Edge extension
    public class LocalBridgeServer
    {
        private readonly string _capturesRoot;
        private readonly Action<string, bool> _onEvent; // (statusText, reloadCatalog)
        private readonly object _sync = new object();
        private readonly Dictionary<string, CatalogSession> _sessions = new Dictionary<string, CatalogSession>(StringComparer.OrdinalIgnoreCase);
        private TcpListener _listener;
        private Thread _acceptThread;
        private volatile bool _running;
        public bool IsListening { get; private set; }
        public int Port { get; private set; }

        public LocalBridgeServer(string capturesRoot, Action<string, bool> onEvent, int port)
        {
            _capturesRoot = capturesRoot;
            _onEvent = onEvent;
            Port = port;
        }

        public bool Start()
        {
            try
            {
                _listener = new TcpListener(IPAddress.Loopback, Port);
                _listener.Start();
                _running = true;
                IsListening = true;
                _acceptThread = new Thread(AcceptLoop) { IsBackground = true };
                _acceptThread.Start();
                return true;
            }
            catch
            {
                IsListening = false;
                return false;
            }
        }

        public void Stop()
        {
            _running = false;
            IsListening = false;
            try { if (_listener != null) _listener.Stop(); } catch { }
        }

        public void ForgetSession(string sid)
        {
            if (string.IsNullOrEmpty(sid)) return;
            lock (_sync) { _sessions.Remove(sid); }
        }

        public bool IsSessionInFlight(string sid)
        {
            if (string.IsNullOrEmpty(sid)) return false;
            lock (_sync)
            {
                CatalogSession s;
                if (!_sessions.TryGetValue(sid, out s)) return false;
                return s.PageCount == 0 && (DateTime.Now - s.CreatedAt).TotalMinutes < 2.0;
            }
        }

        private void AcceptLoop()
        {
            while (_running)
            {
                try
                {
                    TcpClient client = _listener.AcceptTcpClient();
                    ThreadPool.QueueUserWorkItem(_ => HandleClient(client));
                }
                catch
                {
                    if (!_running) break;
                }
            }
        }

        private static Dictionary<string, string> ParseQuery(string qs)
        {
            var map = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            if (string.IsNullOrEmpty(qs)) return map;
            foreach (var part in qs.Split('&'))
            {
                if (string.IsNullOrEmpty(part)) continue;
                int eq = part.IndexOf('=');
                if (eq < 0) map[Uri.UnescapeDataString(part.Replace('+', ' '))] = "";
                else map[Uri.UnescapeDataString(part.Substring(0, eq).Replace('+', ' '))] =
                    Uri.UnescapeDataString(part.Substring(eq + 1).Replace('+', ' '));
            }
            return map;
        }

        private static void WriteResponse(NetworkStream ns, int code, string status, string jsonBody)
        {
            byte[] body = Encoding.UTF8.GetBytes(jsonBody ?? "");
            string hdr = string.Format(CultureInfo.InvariantCulture,
                "HTTP/1.1 {0} {1}\r\n" +
                "Access-Control-Allow-Origin: *\r\n" +
                "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n" +
                "Access-Control-Allow-Headers: Content-Type\r\n" +
                "Content-Type: application/json; charset=utf-8\r\n" +
                "Content-Length: {2}\r\n" +
                "Connection: close\r\n\r\n", code, status, body.Length);
            byte[] hb = Encoding.ASCII.GetBytes(hdr);
            ns.Write(hb, 0, hb.Length);
            if (body.Length > 0) ns.Write(body, 0, body.Length);
        }

        private static int FindHeaderEnd(byte[] buf, int len)
        {
            for (int i = 0; i <= len - 4; i++)
                if (buf[i] == 13 && buf[i + 1] == 10 && buf[i + 2] == 13 && buf[i + 3] == 10)
                    return i + 4;
            return -1;
        }

        private void HandleClient(TcpClient client)
        {
            using (client)
            {
                try
                {
                    client.ReceiveTimeout = 10000;
                    client.SendTimeout = 10000;
                    using (NetworkStream ns = client.GetStream())
                    {
                        var headerBuf = new MemoryStream();
                        byte[] tmp = new byte[8192];
                        int headerEnd = -1;
                        while (headerEnd < 0 && headerBuf.Length < 65536)
                        {
                            int n = ns.Read(tmp, 0, tmp.Length);
                            if (n <= 0) return;
                            headerBuf.Write(tmp, 0, n);
                            byte[] cur = headerBuf.ToArray();
                            headerEnd = FindHeaderEnd(cur, cur.Length);
                        }
                        if (headerEnd < 0) { WriteResponse(ns, 400, "Bad Request", "{\"ok\":false}"); return; }

                        byte[] allInitial = headerBuf.ToArray();
                        string headerText = Encoding.ASCII.GetString(allInitial, 0, headerEnd);
                        string[] lines = headerText.Split(new[] { "\r\n" }, StringSplitOptions.RemoveEmptyEntries);
                        if (lines.Length == 0) return;
                        string[] reqParts = lines[0].Split(' ');
                        if (reqParts.Length < 2) return;
                        string method = reqParts[0].ToUpperInvariant();
                        string rawUrl = reqParts[1];

                        if (method == "OPTIONS") { WriteResponse(ns, 204, "No Content", ""); return; }

                        int contentLength = 0;
                        for (int i = 1; i < lines.Length; i++)
                        {
                            int col = lines[i].IndexOf(':');
                            if (col > 0 && lines[i].Substring(0, col).Trim().Equals("Content-Length", StringComparison.OrdinalIgnoreCase))
                            {
                                int.TryParse(lines[i].Substring(col + 1).Trim(), out contentLength);
                            }
                        }

                        byte[] body = new byte[contentLength];
                        int copied = Math.Min(contentLength, allInitial.Length - headerEnd);
                        if (copied > 0) Buffer.BlockCopy(allInitial, headerEnd, body, 0, copied);
                        int readSoFar = copied;
                        while (readSoFar < contentLength)
                        {
                            int n = ns.Read(body, readSoFar, contentLength - readSoFar);
                            if (n <= 0) break;
                            readSoFar += n;
                        }

                        string path = rawUrl;
                        string qs = "";
                        int qIdx = rawUrl.IndexOf('?');
                        if (qIdx >= 0) { path = rawUrl.Substring(0, qIdx); qs = rawUrl.Substring(qIdx + 1); }
                        var q = ParseQuery(qs);

                        if (path == "/api/ping")
                        {
                            WriteResponse(ns, 200, "OK", "{\"ok\":true,\"version\":\"6.5\"}");
                            return;
                        }

                        if (path == "/api/show")
                        {
                            if (_onEvent != null) _onEvent("__SHOW__", false);
                            WriteResponse(ns, 200, "OK", "{\"ok\":true}");
                            return;
                        }

                        if (path == "/api/session/start" && method == "POST")
                        {
                            string title = q.ContainsKey("title") && !string.IsNullOrWhiteSpace(q["title"]) ? q["title"].Trim() : ("后台课件_" + DateTime.Now.ToString("HHmmss"));
                            foreach (char c in Path.GetInvalidFileNameChars()) title = title.Replace(c, '_');
                            if (title.Length > 120) title = title.Substring(0, 120);
                            string quality = q.ContainsKey("quality") && !string.IsNullOrWhiteSpace(q["quality"]) ? q["quality"].Trim() : "超清";
                            string sid = "run_bg_" + DateTime.Now.ToString("yyyyMMdd_HHmmss_fff") + "_" + Guid.NewGuid().ToString("N").Substring(0, 4);
                            string dir = Path.Combine(_capturesRoot, sid);

                            var sess = new CatalogSession
                            {
                                Id = sid,
                                FolderPath = dir,
                                Title = title,
                                CreatedAt = DateTime.Now,
                                QualityLabel = quality,
                                ExportedPdfPath = ""
                            };
                            // Lazy disk creation: keep in memory until page 1 actually arrives so aborted 0-page scans leave ZERO empty folders!
                            lock (_sync) { _sessions[sid] = sess; }
                            if (_onEvent != null) _onEvent("⚡ 后台通道启动：「" + title + "」", false);
                            WriteResponse(ns, 200, "OK", "{\"ok\":true,\"sessionId\":\"" + sid + "\"}");
                            return;
                        }

                        if (path == "/api/session/page" && method == "POST")
                        {
                            string sid = q.ContainsKey("sessionId") ? q["sessionId"] : "";
                            int pageNum = 1; int total = 0;
                            if (q.ContainsKey("page")) int.TryParse(q["page"], out pageNum);
                            if (q.ContainsKey("total")) int.TryParse(q["total"], out total);
                            string ext = (q.ContainsKey("ext") && q["ext"].ToLowerInvariant() == "png") ? "png" : "jpg";

                            CatalogSession sess = null;
                            lock (_sync) { _sessions.TryGetValue(sid, out sess); }
                            if (sess == null) { WriteResponse(ns, 404, "Not Found", "{\"ok\":false,\"error\":\"session_not_found\"}"); return; }

                            Directory.CreateDirectory(sess.FolderPath);
                            string fileName = string.Format("page_{0:D4}.{1}", Math.Max(1, pageNum), ext);
                            string fullPath = Path.Combine(sess.FolderPath, fileName);
                            File.WriteAllBytes(fullPath, body);

                            int cnt;
                            lock (_sync)
                            {
                                if (!sess.PageFiles.Contains(fullPath)) sess.PageFiles.Add(fullPath);
                                sess.PageFiles.Sort(StringComparer.OrdinalIgnoreCase);
                                sess.PageCount = sess.PageFiles.Count;
                                sess.CacheBytes = SessionStore.MeasureCacheBytes(sess.FolderPath);
                                SessionStore.SaveMeta(sess);
                                cnt = sess.PageCount;
                            }
                            bool shouldRefresh = (cnt == 1 || cnt % 5 == 0 || (total > 0 && cnt >= total));
                            if (_onEvent != null)
                                _onEvent(string.Format("⚡ 后台多开接收：「{0}」第 {1}/{2} 页", sess.Title, cnt, total > 0 ? total : cnt), shouldRefresh);
                            WriteResponse(ns, 200, "OK", "{\"ok\":true,\"count\":" + cnt + "}");
                            return;
                        }

                        if (path == "/api/session/finish" && method == "POST")
                        {
                            string sid = q.ContainsKey("sessionId") ? q["sessionId"] : "";
                            CatalogSession sess = null;
                            lock (_sync) { _sessions.TryGetValue(sid, out sess); }
                            if (sess != null)
                            {
                                if (sess.PageCount > 0)
                                {
                                    lock (_sync) { SessionStore.SaveMeta(sess); }
                                    if (_onEvent != null)
                                        _onEvent(string.Format("⚡ 后台扫描完成：「{0}」共 {1} 页！点「☰ 目录」预览或导出 PDF", sess.Title, sess.PageCount), true);
                                }
                                else
                                {
                                    lock (_sync) { _sessions.Remove(sid); }
                                    try { if (Directory.Exists(sess.FolderPath)) Directory.Delete(sess.FolderPath, true); } catch { }
                                }
                            }
                            WriteResponse(ns, 200, "OK", "{\"ok\":true}");
                            return;
                        }

                        WriteResponse(ns, 404, "Not Found", "{\"ok\":false}");
                    }
                }
                catch (Exception ex)
                {
                    if (_onEvent != null) _onEvent("⚠ 后台通道异常：" + ex.Message, false);
                }
            }
        }
    }

    public enum RecState { Idle, Recording, Paused, Resumed, Completed }

    public class FloatingRecorderForm : Form
    {
        private readonly string _baseDir;
        private readonly string _capturesRoot;
        private CatalogSession _activeSession;
        private List<CatalogSession> _catalog = new List<CatalogSession>();
        private readonly List<CapturedPage> _pages = new List<CapturedPage>();
        private int _fileSeq = 0;

        private Rectangle _cropRect = Rectangle.Empty;
        private Point _clickPt = Point.Empty;
        private IntPtr _targetHwnd = IntPtr.Zero;
        private string _targetPrefix = "";

        private volatile RecState _state = RecState.Idle;
        private volatile QualityTier _selectedQuality = QualityTier.Ultra;
        private volatile bool _stopRequested = false;
        private volatile bool _pauseRequested = false;
        private volatile bool _auditMode = false;
        private int _auditCursor = 0, _auditSlideNum = 0, _auditInserted = 0, _auditSkipped = 0;
        private Thread _worker;

        private bool _barDragging;
        private Point _barDragStart;
        private float _scale = 1.0f;

        // Drawer animation state
        private int _compactH, _expandedH;
        private bool _drawerOpen = false;
        private bool _animating = false;
        private int _animStartH, _animTargetH, _animAnchorBottom;
        private bool _animExpandUp = true;
        private Stopwatch _animWatch;
        private System.Windows.Forms.Timer _animTimer;

        // Controls - Main Compact Panel (docked Bottom)
        private Panel _compactPanel;
        private Panel _header;
        private Label _lblTitle, _lblState, _lblCount, _lblInfo;
        private NumericUpDown _numTotal, _numWait;
        private ComboBox _cmbQuality, _cmbMode;
        private CheckBox _chkAudit;
        private Button _btnCatalog, _btnPin, _btnHide, _btnPickPt, _btnNewTask, _btnImport, _btnDedupe, _btnCrop, _btnMain, _btnSnap, _btnPreview, _btnExport, _btnClose;

        // Controls - Expandable Catalog Drawer (docked Fill above Compact Panel)
        private Panel _drawerPanel;
        private Button _btnSelectAll, _btnOpenCacheDir;
        private Label _lblStorage;
        private CheckBox _chkAutoClean;
        private Button _btnCleanExported;
        private ListView _lvCatalog;
        private Button _btnCatPreview, _btnCatLoad, _btnCatExport, _btnCatRange, _btnCatRename, _btnCatOpen, _btnCatClean, _btnCatDel;
        private ToolTip _toolTip;
        private bool _updatingCatalogList = false;

        private System.Windows.Forms.Timer _hotkeyTimer;
        private bool _f8WasDown, _f9WasDown, _escWasDown;
        private LocalBridgeServer _bridge;
        private NotifyIcon _trayIcon;
        private ContextMenuStrip _trayMenu;
        private Icon _appIcon;

        private readonly Color ColBg = Color.FromArgb(20, 35, 48);
        private readonly Color ColDrawer = Color.FromArgb(15, 27, 38);
        private readonly Color ColHeader = Color.FromArgb(13, 24, 34);
        private readonly Color ColTeal = Color.FromArgb(8, 128, 114);
        private readonly Color ColGreen = Color.FromArgb(18, 148, 98);
        private readonly Color ColAmber = Color.FromArgb(196, 116, 16);
        private readonly Color ColBlue = Color.FromArgb(30, 96, 145);
        private readonly Color ColPurple = Color.FromArgb(108, 72, 166);
        private readonly Color ColSoft = Color.FromArgb(44, 67, 86);
        private readonly Color ColDanger = Color.FromArgb(148, 50, 56);

        public FloatingRecorderForm(string baseDir)
        {
            _baseDir = baseDir;
            _capturesRoot = Path.Combine(_baseDir, "captures");
            Directory.CreateDirectory(_capturesRoot);

            CreateFreshActiveSession("课件_" + DateTime.Now.ToString("HHmm"));
            InitUI();
            ReloadCatalog();

            _bridge = new LocalBridgeServer(_capturesRoot, (msg, reload) =>
            {
                SafeUI(() =>
                {
                    if (msg == "__SHOW__") { RestoreFromTray(); return; }
                    if (reload) ReloadCatalog();
                    _lblInfo.Text = msg;
                });
            }, 19527);
            bool bridgeOk = _bridge.Start();
            UpdateUIState(bridgeOk
                ? "⚡ 后台多开通道已就绪(19527)｜可用 Edge 扩展不抢鼠标多标签并发，也支持本窗口录屏"
                : "已加载目录（点右上角「☰ 目录」预览/导出/清缓存）");
        }

        private int S(int px) { return (int)Math.Round(px * _scale); }

        private string QualityLabelFromIndex(int idx)
        {
            if (idx == 0) return "标准";
            if (idx == 1) return "高清";
            if (idx == 3) return "无损";
            return "超清";
        }

        private QualityTier CurrentQualityTier()
        {
            return _selectedQuality;
        }

        private void CreateFreshActiveSession(string title)
        {
            string stamp = DateTime.Now.ToString("yyyyMMdd_HHmmss_fff");
            string dir = Path.Combine(_capturesRoot, "run_" + stamp);
            // Lazy folder creation: do not touch disk until at least 1 slide is captured
            _activeSession = new CatalogSession
            {
                Id = "run_" + stamp,
                FolderPath = dir,
                Title = title,
                CreatedAt = DateTime.Now,
                QualityLabel = QualityLabelFromIndex((int)_selectedQuality),
                ExportedPdfPath = ""
            };
            _pages.Clear();
            _fileSeq = 0;
            _auditCursor = 0; _auditSlideNum = 0; _auditInserted = 0; _auditSkipped = 0;
            _state = RecState.Idle;
        }

        private void SyncActiveSessionMeta()
        {
            if (_activeSession == null) return;
            _activeSession.PageFiles = new List<string>();
            foreach (var p in _pages) _activeSession.PageFiles.Add(p.FilePath);
            _activeSession.PageCount = _pages.Count;
            _activeSession.CacheCleared = (_pages.Count == 0 && !string.IsNullOrEmpty(_activeSession.ExportedPdfPath));
            _activeSession.CacheBytes = SessionStore.MeasureCacheBytes(_activeSession.FolderPath);
            _activeSession.QualityLabel = QualityLabelFromIndex((int)_selectedQuality);
            if (_pages.Count > 0 || !string.IsNullOrEmpty(_activeSession.ExportedPdfPath))
                SessionStore.SaveMeta(_activeSession);
        }

        private Button MakeBtn(string text, int x, int y, int w, int h, Color bg)
        {
            var b = new Button();
            b.Text = text;
            b.SetBounds(S(x), S(y), S(w), S(h));
            b.FlatStyle = FlatStyle.Flat;
            b.FlatAppearance.BorderSize = 0;
            b.BackColor = bg;
            b.ForeColor = Color.White;
            b.Font = new Font("Microsoft YaHei", 8.5f, FontStyle.Bold);
            b.Cursor = Cursors.Hand;
            b.TabStop = false;
            return b;
        }

        private void InitUI()
        {
            using (var g = Graphics.FromHwnd(IntPtr.Zero)) { _scale = Math.Max(1.0f, g.DpiX / 96.0f); }
            this.DoubleBuffered = true;
            this.AutoScaleMode = AutoScaleMode.None;
            this.FormBorderStyle = FormBorderStyle.None;
            this.TopMost = true;
            this.StartPosition = FormStartPosition.Manual;
            this.BackColor = Color.FromArgb(52, 118, 134);
            this.Padding = new Padding(2);
            this.ForeColor = Color.White;
            this.Opacity = 0.96;
            this.Text = "课件录屏翻页 6.5";
            _toolTip = new ToolTip { InitialDelay = 250, ShowAlways = true };

            int barW = S(586);
            _compactH = S(176) + 4;
            _expandedH = S(444) + 4;
            this.ClientSize = new Size(barW + 4, _compactH);

            Rectangle wa = Screen.PrimaryScreen.WorkingArea;
            this.Location = new Point(wa.Right - this.Width - S(18), wa.Bottom - this.Height - S(18));

            // 1. Expandable Catalog Drawer (hidden when compact, glides smoothly upward above controls)
            _drawerPanel = new Panel { Dock = DockStyle.Fill, BackColor = ColDrawer, Visible = false, Padding = new Padding(S(8), S(8), S(8), S(4)) };

            var drawerTop = new Panel { Dock = DockStyle.Top, Height = S(30), BackColor = ColDrawer };
            _btnSelectAll = MakeBtn("全选", 0, 2, 50, 24, ColSoft);
            _btnSelectAll.Click += (s, e) => ToggleSelectAllCatalog();
            _toolTip.SetToolTip(_btnSelectAll, "全选 / 取消全选（也支持勾选左侧方框，或按 Ctrl+A / Ctrl+点击 / Shift+点击多选）");

            _lblStorage = new Label
            {
                Text = "C:盘缓存 0 MB",
                Left = S(55), Top = S(5), Width = S(242), Height = S(20),
                AutoEllipsis = true,
                Font = new Font("Microsoft YaHei", 8.4f, FontStyle.Bold),
                ForeColor = Color.FromArgb(148, 232, 218)
            };
            _toolTip.SetToolTip(_lblStorage, "缓存实际存储目录：" + _capturesRoot);

            _chkAutoClean = new CheckBox
            {
                Text = "导出后清缓存",
                Left = S(300), Top = S(4), Width = S(100), Height = S(22),
                Font = new Font("Microsoft YaHei", 8.0f),
                ForeColor = Color.FromArgb(196, 214, 224),
                BackColor = ColDrawer,
                Cursor = Cursors.Hand
            };
            _btnOpenCacheDir = MakeBtn("看缓存盘", 403, 2, 76, 24, ColSoft);
            _btnOpenCacheDir.Click += (s, e) => OpenCapturesRootInExplorer();
            _toolTip.SetToolTip(_btnOpenCacheDir, "在资源管理器中打开缓存目录：" + _capturesRoot);

            _btnCleanExported = MakeBtn("清已导出", 484, 2, 84, 24, ColSoft);
            _btnCleanExported.Click += (s, e) => CleanAllExportedCaches();
            _toolTip.SetToolTip(_btnCleanExported, "一键清理所有已导出 PDF 的临时图片缓存及空目录");
            drawerTop.Controls.AddRange(new Control[] { _btnSelectAll, _lblStorage, _chkAutoClean, _btnOpenCacheDir, _btnCleanExported });

            var drawerBottom = new Panel { Dock = DockStyle.Bottom, Height = S(36), BackColor = ColDrawer };
            _btnCatPreview = MakeBtn("预览",     0,   6, 58, 26, Color.FromArgb(24, 118, 152)); _btnCatPreview.Click += (s, e) => PreviewSelectedCatalogSession();
            _btnCatLoad    = MakeBtn("加载",     62,  6, 60, 26, ColTeal);   _btnCatLoad.Click += (s, e) => LoadSelectedCatalogSession();
            _btnCatExport  = MakeBtn("导出PDF",  126, 6, 80, 26, ColBlue);   _btnCatExport.Click += (s, e) => ExportSelectedCatalogSession();
            _btnCatRange   = MakeBtn("选页导出", 210, 6, 72, 26, ColPurple); _btnCatRange.Click += (s, e) => ExportRangeSelectedCatalogSession();
            _btnCatRename  = MakeBtn("重命名",   286, 6, 60, 26, ColSoft);   _btnCatRename.Click += (s, e) => RenameSelectedCatalogSession();
            _btnCatOpen    = MakeBtn("打开PDF",  350, 6, 68, 26, ColSoft);   _btnCatOpen.Click += (s, e) => OpenSelectedPdfLocation();
            _btnCatClean   = MakeBtn("清缓存",   422, 6, 72, 26, ColAmber);  _btnCatClean.Click += (s, e) => CleanSelectedCatalogCache();
            _btnCatDel     = MakeBtn("删除",     498, 6, 70, 26, ColDanger); _btnCatDel.Click += (s, e) => DeleteSelectedCatalogSession();
            drawerBottom.Controls.AddRange(new Control[] { _btnCatPreview, _btnCatLoad, _btnCatExport, _btnCatRange, _btnCatRename, _btnCatOpen, _btnCatClean, _btnCatDel });

            _lvCatalog = new ListView
            {
                Dock = DockStyle.Fill,
                View = View.Details,
                FullRowSelect = true,
                CheckBoxes = true,
                MultiSelect = true,
                HideSelection = false,
                BorderStyle = BorderStyle.FixedSingle,
                BackColor = Color.FromArgb(24, 41, 56),
                ForeColor = Color.White,
                Font = new Font("Microsoft YaHei", 8.6f)
            };
            _lvCatalog.Columns.Add("课件名称（勾选多选）", S(224));
            _lvCatalog.Columns.Add("页数", S(54), HorizontalAlignment.Right);
            _lvCatalog.Columns.Add("画质", S(48), HorizontalAlignment.Center);
            _lvCatalog.Columns.Add("缓存", S(72), HorizontalAlignment.Right);
            _lvCatalog.Columns.Add("状态", S(126));
            _lvCatalog.DoubleClick += (s, e) => { if (GetTargetCatalogSessions().Count == 1) LoadSelectedCatalogSession(); };
            _lvCatalog.SelectedIndexChanged += (s, e) => { if (!_updatingCatalogList) UpdateCatalogButtons(); };
            _lvCatalog.ItemChecked += (s, e) => { if (!_updatingCatalogList) UpdateCatalogButtons(); };
            _lvCatalog.KeyDown += OnCatalogKeyDown;

            _drawerPanel.Controls.Add(_lvCatalog);
            _drawerPanel.Controls.Add(drawerTop);
            _drawerPanel.Controls.Add(drawerBottom);

            // 2. Main Compact Control Bar (docked Bottom so it stays anchored during animation!)
            _compactPanel = new Panel { Dock = DockStyle.Bottom, Height = S(176), BackColor = ColBg };

            _header = new Panel { BackColor = ColHeader, Cursor = Cursors.SizeAll };
            _header.SetBounds(0, 0, barW, S(36));

            _lblTitle = new Label { Text = "课件录屏翻页 6.5", Font = new Font("Microsoft YaHei", 9.2f, FontStyle.Bold), ForeColor = Color.FromArgb(190, 224, 232) };
            _lblTitle.SetBounds(S(10), S(8), S(126), S(20));

            _lblState = new Label { Text = "待开始", TextAlign = ContentAlignment.MiddleCenter, Font = new Font("Microsoft YaHei", 8.5f, FontStyle.Bold), BackColor = ColBlue, ForeColor = Color.White };
            _lblState.SetBounds(S(140), S(6), S(68), S(24));

            _lblCount = new Label { Text = "已收 0 / 127 页", TextAlign = ContentAlignment.MiddleRight, Font = new Font("Microsoft YaHei", 9.0f, FontStyle.Bold), ForeColor = Color.FromArgb(120, 245, 214) };
            _lblCount.SetBounds(S(212), S(7), S(162), S(22));

            _btnCatalog = MakeBtn("☰ 目录(0)", 378, 5, 92, 26, ColSoft);
            _btnCatalog.Click += (s, e) => ToggleDrawer();

            _btnPin = MakeBtn("置顶", 474, 5, 48, 26, ColTeal);
            _btnPin.Font = new Font("Microsoft YaHei", 8.0f, FontStyle.Bold);
            _btnPin.Click += (s, e) => ToggleTopMost();

            _btnHide = MakeBtn("—", 526, 5, 28, 26, ColSoft);
            _btnHide.Font = new Font("Microsoft YaHei", 9.5f, FontStyle.Bold);
            _btnHide.Click += (s, e) => HideToTray();

            _btnClose = MakeBtn("×", 556, 5, 26, 26, ColHeader);
            _btnClose.Font = new Font("Microsoft YaHei", 11f, FontStyle.Bold);
            _btnClose.Click += (s, e) => TryCloseForm();

            foreach (Control c in new Control[] { _header, _lblTitle, _lblState, _lblCount })
            {
                c.MouseDown += (s, e) => { if (e.Button == MouseButtons.Left) { _barDragging = true; _barDragStart = Cursor.Position; } };
                c.MouseMove += (s, e) => { if (_barDragging) { Point cur = Cursor.Position; this.Location = new Point(this.Left + (cur.X - _barDragStart.X), this.Top + (cur.Y - _barDragStart.Y)); _barDragStart = cur; } };
                c.MouseUp += (s, e) => { _barDragging = false; };
            }
            _header.Controls.AddRange(new Control[] { _lblTitle, _lblState, _lblCount, _btnCatalog, _btnPin, _btnHide, _btnClose });

            InitTrayIcon();

            // Row 1: Total | Wait | Quality | Flip Mode | Pick Point
            var lblT = new Label { Text = "页数", Left = S(10), Top = S(47), Width = S(32), Height = S(20), Font = new Font("Microsoft YaHei", 8.3f), ForeColor = Color.FromArgb(196, 214, 224) };
            _numTotal = new NumericUpDown { Left = S(44), Top = S(44), Width = S(52), Minimum = 1, Maximum = 999, Value = 127, Font = new Font("Microsoft YaHei", 8.8f) };
            _numTotal.ValueChanged += (s, e) => RefreshCounter();

            var lblW = new Label { Text = "等(秒)", Left = S(102), Top = S(47), Width = S(40), Height = S(20), Font = new Font("Microsoft YaHei", 8.3f), ForeColor = Color.FromArgb(196, 214, 224) };
            _numWait = new NumericUpDown { Left = S(144), Top = S(44), Width = S(48), Minimum = 0.3m, Maximum = 15, DecimalPlaces = 1, Increment = 0.3m, Value = 1.2m, Font = new Font("Microsoft YaHei", 8.8f) };

            var lblQ = new Label { Text = "画质", Left = S(198), Top = S(47), Width = S(32), Height = S(20), Font = new Font("Microsoft YaHei", 8.3f), ForeColor = Color.FromArgb(196, 214, 224) };
            _cmbQuality = new ComboBox { Left = S(232), Top = S(44), Width = S(96), DropDownStyle = ComboBoxStyle.DropDownList, Font = new Font("Microsoft YaHei", 8.3f) };
            _cmbQuality.Items.AddRange(new object[] { "标准(省空间)", "高清(均衡)", "超清(推荐)", "无损(PNG)" });
            _cmbQuality.SelectedIndex = 2;
            _cmbQuality.SelectedIndexChanged += (s, e) =>
            {
                int idx = _cmbQuality.SelectedIndex;
                _selectedQuality = (idx >= 0 && idx <= 3) ? (QualityTier)idx : QualityTier.Ultra;
                UpdateUIState("已切换画质档位：" + QualityLabelFromIndex((int)_selectedQuality) + (idx == 3 ? "（PNG 无损压缩，文字最锐利）" : ""));
            };

            _cmbMode = new ComboBox { Left = S(334), Top = S(44), Width = S(148), DropDownStyle = ComboBoxStyle.DropDownList, Font = new Font("Microsoft YaHei", 8.3f) };
            _cmbMode.Items.AddRange(new object[] { "点击下一页(>)", "键盘 PageDown", "键盘 向下键(↓)", "键盘 向右键(→)", "键盘 空格", "鼠标滚轮向下" });
            _cmbMode.SelectedIndex = 0;
            _cmbMode.SelectedIndexChanged += (s, e) => UpdatePickButtonText();

            _btnPickPt = MakeBtn("设翻页点", 488, 43, 88, 26, ColSoft);
            _btnPickPt.Click += (s, e) => PickFlipPoint();

            // Row 2: Quick Audit | New Next PDF | Import PDF | Smart Dedupe
            _chkAudit = new CheckBox
            {
                Text = "快速检查补漏（重复跳过，漏页插位）",
                Left = S(10), Top = S(79), Width = S(276), Height = S(24),
                Font = new Font("Microsoft YaHei", 8.5f, FontStyle.Bold),
                ForeColor = Color.FromArgb(170, 238, 255),
                BackColor = ColBg,
                Cursor = Cursors.Hand
            };
            _chkAudit.CheckedChanged += (s, e) =>
            {
                _auditMode = _chkAudit.Checked;
                if (_auditMode)
                {
                    _auditCursor = 0; _auditSlideNum = 0; _auditInserted = 0; _auditSkipped = 0;
                    UpdateUIState("已开启「快速检查补漏」：把课件切回第 1 页后点「▶ 开始检查」！");
                }
                else UpdateUIState("已切回普通同步录制模式。");
            };

            _btnNewTask = MakeBtn("新建下一份", 292, 77, 94, 26, ColTeal);
            _btnNewTask.Click += (s, e) => StartNewNextSession();

            _btnImport = MakeBtn("导入PDF", 392, 77, 88, 26, ColPurple);
            _btnImport.Click += (s, e) => ImportExistingPdf();

            _btnDedupe = MakeBtn("一键去重", 486, 77, 90, 26, ColSoft);
            _btnDedupe.Click += (s, e) => RunSmartDedupe();

            // Row 3: Primary Action Row
            _btnCrop = MakeBtn("框选课件", 10, 112, 96, 34, ColSoft);
            _btnCrop.Click += (s, e) => PickCropRect();

            _btnMain = MakeBtn("▶ 开始", 112, 112, 152, 34, ColTeal);
            _btnMain.Font = new Font("Microsoft YaHei", 10f, FontStyle.Bold);
            _btnMain.Click += (s, e) => ToggleStartPauseResume();

            _btnSnap = MakeBtn("补拍1页", 270, 112, 84, 34, ColSoft);
            _btnSnap.Click += (s, e) => ManualSnapOne();

            _btnPreview = MakeBtn("预览", 360, 112, 86, 34, Color.FromArgb(24, 118, 152));
            _btnPreview.Font = new Font("Microsoft YaHei", 9.5f, FontStyle.Bold);
            _btnPreview.Click += (s, e) => PreviewActiveSession();

            _btnExport = MakeBtn("导出 PDF", 452, 112, 124, 34, ColBlue);
            _btnExport.Font = new Font("Microsoft YaHei", 9.5f, FontStyle.Bold);
            _btnExport.Click += (s, e) => ExportActivePdf();

            // Row 4: Live Info
            _lblInfo = new Label { Font = new Font("Microsoft YaHei", 8.2f), ForeColor = Color.FromArgb(174, 206, 218), AutoEllipsis = true };
            _lblInfo.SetBounds(S(10), S(152), S(566), S(19));

            _compactPanel.Controls.AddRange(new Control[] {
                _header, lblT, _numTotal, lblW, _numWait, lblQ, _cmbQuality, _cmbMode, _btnPickPt,
                _chkAudit, _btnNewTask, _btnImport, _btnDedupe,
                _btnCrop, _btnMain, _btnSnap, _btnPreview, _btnExport, _lblInfo
            });

            this.Controls.Add(_drawerPanel);
            this.Controls.Add(_compactPanel);

            this.Paint += (s, e) =>
            {
                using (var pen = new Pen(Color.FromArgb(52, 118, 134), 2))
                    e.Graphics.DrawRectangle(pen, 1, 1, this.ClientSize.Width - 2, this.ClientSize.Height - 2);
            };

            // Animation timer (60fps ease-out cubic)
            _animTimer = new System.Windows.Forms.Timer { Interval = 15 };
            _animTimer.Tick += OnAnimateDrawerTick;

            // Global hotkeys (F8 pause/resume, Esc pause)
            _hotkeyTimer = new System.Windows.Forms.Timer { Interval = 80 };
            _hotkeyTimer.Tick += OnHotkeyTick;
            _hotkeyTimer.Start();
        }

        private void ToggleDrawer()
        {
            if (_animating) return;
            _drawerOpen = !_drawerOpen;
            if (_drawerOpen)
            {
                ReloadCatalog();
                _drawerPanel.Visible = true;
            }
            _animStartH = this.Height;
            _animTargetH = _drawerOpen ? _expandedH : _compactH;
            _animAnchorBottom = this.Bottom;
            Rectangle wa = Screen.FromControl(this).WorkingArea;
            _animExpandUp = (_animAnchorBottom - _expandedH >= wa.Top);
            _animWatch = Stopwatch.StartNew();
            _animating = true;
            _animTimer.Start();
            UpdateCatalogButtonLabel();
        }

        private void OnAnimateDrawerTick(object sender, EventArgs e)
        {
            const double durationMs = 210.0;
            double t = Math.Min(1.0, _animWatch.ElapsedMilliseconds / durationMs);
            double ease = 1.0 - Math.Pow(1.0 - t, 3.0); // smooth cubic ease-out
            int newH = _animStartH + (int)Math.Round((_animTargetH - _animStartH) * ease);

            if (_animExpandUp)
                this.SetBounds(this.Left, _animAnchorBottom - newH, this.Width, newH);
            else
                this.Height = newH;

            if (t >= 1.0)
            {
                _animTimer.Stop();
                _animating = false;
                if (!_drawerOpen) _drawerPanel.Visible = false;
                this.Invalidate();
            }
        }

        private string FormatSize(long bytes)
        {
            if (bytes <= 0) return "0 MB";
            if (bytes < 1048576) return string.Format("{0:0.0} KB", bytes / 1024.0);
            return string.Format("{0:0.1} MB", bytes / 1048576.0);
        }

        private void UpdateCatalogButtonLabel()
        {
            string arrow = _drawerOpen ? "▼" : "▲";
            _btnCatalog.Text = string.Format("☰ 目录({0}){1}", _catalog.Count, arrow);
            _btnCatalog.BackColor = _drawerOpen ? ColTeal : ColSoft;
        }

        private string GetCacheDriveLabel()
        {
            try
            {
                string root = Path.GetPathRoot(_capturesRoot);
                if (!string.IsNullOrEmpty(root))
                    return root.TrimEnd('\\', '/') + "盘";
            }
            catch { }
            return "本地盘";
        }

        private void OpenCapturesRootInExplorer()
        {
            try
            {
                Directory.CreateDirectory(_capturesRoot);
                Process.Start("explorer.exe", "\"" + _capturesRoot + "\"");
            }
            catch (Exception ex)
            {
                MessageBox.Show(this, "打开缓存目录失败：" + ex.Message, "提示", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            }
        }

        private void OnCatalogKeyDown(object sender, KeyEventArgs e)
        {
            if (e.Control && e.KeyCode == Keys.A)
            {
                ToggleSelectAllCatalog(true);
                e.SuppressKeyPress = true;
                e.Handled = true;
            }
            else if (e.KeyCode == Keys.Delete)
            {
                if (_btnCatDel != null && _btnCatDel.Enabled) DeleteSelectedCatalogSession();
                e.SuppressKeyPress = true;
                e.Handled = true;
            }
        }

        private void ToggleSelectAllCatalog(bool forceAll = false)
        {
            if (_lvCatalog.Items.Count == 0) return;
            bool shouldCheck = forceAll || (_lvCatalog.CheckedItems.Count < _lvCatalog.Items.Count);
            _updatingCatalogList = true;
            _lvCatalog.BeginUpdate();
            try
            {
                foreach (ListViewItem it in _lvCatalog.Items)
                {
                    it.Checked = shouldCheck;
                    it.Selected = shouldCheck;
                }
            }
            finally
            {
                _lvCatalog.EndUpdate();
                _updatingCatalogList = false;
            }
            UpdateCatalogButtons();
        }

        private void ReloadCatalog()
        {
            SyncActiveSessionMeta();
            string activeKeep = (_activeSession != null && _pages.Count > 0) ? _activeSession.FolderPath : "";
            SessionStore.PruneEmptyOrphans(_capturesRoot, activeKeep, id => _bridge != null && _bridge.IsSessionInFlight(id));
            _catalog = SessionStore.LoadAll(_capturesRoot, activeKeep);

            var prevChecked = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var prevSelected = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (ListViewItem it in _lvCatalog.CheckedItems)
            {
                var cs = it.Tag as CatalogSession;
                if (cs != null) prevChecked.Add(cs.Id);
            }
            foreach (ListViewItem it in _lvCatalog.SelectedItems)
            {
                var cs = it.Tag as CatalogSession;
                if (cs != null) prevSelected.Add(cs.Id);
            }

            _updatingCatalogList = true;
            _lvCatalog.BeginUpdate();
            try
            {
                _lvCatalog.Items.Clear();
                foreach (var s in _catalog)
                {
                    bool isActive = (_activeSession != null && string.Equals(s.FolderPath, _activeSession.FolderPath, StringComparison.OrdinalIgnoreCase));
                    string name = (isActive ? "★ " : "") + s.Title;
                    string status;
                    if (!string.IsNullOrEmpty(s.ExportedPdfPath))
                        status = s.CacheCleared ? "已导出✓(已清缓存)" : "已导出✓";
                    else if (s.CacheCleared)
                        status = "未导出(已清缓存)";
                    else
                        status = isActive ? "当前任务(未导出)" : "未导出";

                    var item = new ListViewItem(name);
                    item.SubItems.Add(s.PageCount + " 页");
                    item.SubItems.Add(s.QualityLabel ?? "超清");
                    item.SubItems.Add(FormatSize(s.CacheBytes));
                    item.SubItems.Add(status);
                    item.Tag = s;
                    if (prevChecked.Contains(s.Id)) item.Checked = true;
                    if (prevSelected.Contains(s.Id)) item.Selected = true;
                    if (isActive) item.ForeColor = Color.FromArgb(120, 245, 214);
                    else if (s.CacheCleared && string.IsNullOrEmpty(s.ExportedPdfPath)) item.ForeColor = Color.FromArgb(142, 162, 176);
                    else if (!string.IsNullOrEmpty(s.ExportedPdfPath)) item.ForeColor = Color.FromArgb(182, 226, 200);
                    _lvCatalog.Items.Add(item);
                }
            }
            finally
            {
                _lvCatalog.EndUpdate();
                _updatingCatalogList = false;
            }

            UpdateCatalogButtonLabel();
            UpdateCatalogButtons();
        }

        // Prefer checked checkboxes if any are ticked; otherwise fall back to highlighted row multi-selection (Ctrl/Shift+Click)
        private List<CatalogSession> GetTargetCatalogSessions()
        {
            var list = new List<CatalogSession>();
            if (_lvCatalog.CheckedItems.Count > 0)
            {
                foreach (ListViewItem it in _lvCatalog.CheckedItems)
                {
                    var s = it.Tag as CatalogSession;
                    if (s != null) list.Add(s);
                }
                return list;
            }
            foreach (ListViewItem it in _lvCatalog.SelectedItems)
            {
                var s = it.Tag as CatalogSession;
                if (s != null) list.Add(s);
            }
            return list;
        }

        private CatalogSession SelectedCatalogSession()
        {
            var targets = GetTargetCatalogSessions();
            return targets.Count == 1 ? targets[0] : null;
        }

        private void RefreshStorageBanner(List<CatalogSession> targets)
        {
            int dirCnt, fileCnt;
            long realDiskBytes = SessionStore.MeasureTotalDiskBytes(_capturesRoot, out dirCnt, out fileCnt);
            string drive = GetCacheDriveLabel();
            if (targets != null && targets.Count > 1)
            {
                long selBytes = 0;
                foreach (var s in targets) selBytes += s.CacheBytes;
                _lblStorage.Text = string.Format("已选 {0}/{1} 份({2})｜{3}总占 {4}",
                    targets.Count, _catalog.Count, FormatSize(selBytes), drive, FormatSize(realDiskBytes));
            }
            else
            {
                _lblStorage.Text = string.Format("{0}实占 {1}（共 {2} 份 · {3} 文件）",
                    drive, FormatSize(realDiskBytes), _catalog.Count, fileCnt);
            }
            if (_btnSelectAll != null)
            {
                bool allChecked = (_lvCatalog.Items.Count > 0 && _lvCatalog.CheckedItems.Count == _lvCatalog.Items.Count);
                _btnSelectAll.Text = allChecked ? "全不选" : "全选";
                _btnSelectAll.BackColor = allChecked ? ColTeal : ColSoft;
            }
        }

        private void SetBtnState(Button b, bool enabled, Color activeBg)
        {
            b.Enabled = enabled;
            b.BackColor = enabled ? activeBg : Color.FromArgb(30, 44, 56);
        }

        private void UpdateCatalogButtons()
        {
            bool running = (_state == RecState.Recording || _state == RecState.Resumed);
            var targets = GetTargetCatalogSessions();
            int n = targets.Count;
            var single = (n == 1) ? targets[0] : null;

            bool singleHasFiles = (single != null && single.PageFiles != null && single.PageFiles.Count > 0);
            bool singleHasPdf = (single != null && !string.IsNullOrEmpty(single.ExportedPdfPath) && File.Exists(single.ExportedPdfPath));

            int exportableCnt = 0;
            int cleanableCnt = 0;
            foreach (var t in targets)
            {
                if (t.PageFiles != null && t.PageFiles.Count > 0) exportableCnt++;
                if (t.CacheBytes > 0) cleanableCnt++;
            }

            _btnCatExport.Text = (n > 1) ? string.Format("导出({0})", exportableCnt) : "导出PDF";
            _btnCatClean.Text  = (n > 1) ? string.Format("清缓存({0})", cleanableCnt) : "清缓存";
            _btnCatDel.Text    = (n > 1) ? string.Format("删除({0})", n) : "删除";

            SetBtnState(_btnCatPreview, !running && singleHasFiles,      Color.FromArgb(24, 118, 152));
            SetBtnState(_btnCatLoad,    !running && singleHasFiles,      ColTeal);
            SetBtnState(_btnCatExport,  !running && exportableCnt > 0,   ColBlue);
            SetBtnState(_btnCatRange,   !running && singleHasFiles,      ColPurple);
            SetBtnState(_btnCatRename,  !running && single != null,      ColSoft);
            SetBtnState(_btnCatOpen,    singleHasPdf,                    ColSoft);
            SetBtnState(_btnCatClean,   !running && cleanableCnt > 0,    ColAmber);
            SetBtnState(_btnCatDel,     !running && n > 0,               ColDanger);
            SetBtnState(_btnCleanExported, !running && _catalog.Count > 0, ColSoft);

            RefreshStorageBanner(targets);
        }

        private void StartNewNextSession()
        {
            if (_pages.Count > 0) SyncActiveSessionMeta();
            string defaultName = "课件_" + DateTime.Now.ToString("HHmmss");
            if (_targetHwnd != IntPtr.Zero)
            {
                string title = Native.GetTitle(_targetHwnd);
                if (!string.IsNullOrEmpty(title))
                {
                    string clean = title.Split(new[] { " - ", " — " }, StringSplitOptions.None)[0].Trim();
                    foreach (char c in Path.GetInvalidFileNameChars()) clean = clean.Replace(c, '_');
                    if (!string.IsNullOrEmpty(clean) && !clean.Contains("课件保存助手"))
                        defaultName = (clean.Length > 28 ? clean.Substring(0, 28) : clean) + "_" + DateTime.Now.ToString("HHmm");
                }
            }
            CreateFreshActiveSession(defaultName);
            _chkAudit.Checked = false;
            ReloadCatalog();
            UpdateUIState("已归档上一份至目录并开启新任务（保留了框选与翻页点，切到新课件第 1 页点「▶ 开始」即可）");
        }

        private void LoadSelectedCatalogSession()
        {
            var sel = SelectedCatalogSession();
            if (sel == null || sel.PageFiles.Count == 0) return;

            UpdateUIState("正在加载「" + sel.Title + "」的 " + sel.PageFiles.Count + " 页...");
            Application.DoEvents();
            SyncActiveSessionMeta();

            _pages.Clear();
            foreach (var fp in sel.PageFiles)
            {
                if (!File.Exists(fp)) continue;
                using (var bmp = new Bitmap(fp))
                {
                    _pages.Add(new CapturedPage
                    {
                        FilePath = fp,
                        Width = bmp.Width,
                        Height = bmp.Height,
                        Signature = SlideComparer.ExtractSignature(bmp)
                    });
                }
            }
            _activeSession = sel;
            _fileSeq = _pages.Count + 10;
            _numTotal.Value = Math.Max(_numTotal.Minimum, Math.Min(_numTotal.Maximum, Math.Max(1, _pages.Count)));
            _auditCursor = 0; _auditSlideNum = 0; _auditInserted = 0; _auditSkipped = 0;
            _state = RecState.Paused;
            ReloadCatalog();
            UpdateUIState(string.Format("已加载「{0}」（{1} 页），可直接导出、去重或勾选「快速检查补漏」继续！", sel.Title, _pages.Count));
        }

        private void ExportSessionToPdf(CatalogSession session, List<string> files)
        {
            if (files == null || files.Count == 0)
            {
                MessageBox.Show(this, "该记录的图像缓存已清理，无法重新生成 PDF。", "提示", MessageBoxButtons.OK, MessageBoxIcon.Information);
                return;
            }
            using (var sfd = new SaveFileDialog())
            {
                sfd.InitialDirectory = !string.IsNullOrEmpty(session.ExportedPdfPath) && Directory.Exists(Path.GetDirectoryName(session.ExportedPdfPath))
                    ? Path.GetDirectoryName(session.ExportedPdfPath)
                    : _baseDir;
                sfd.Filter = "PDF 文件 (*.pdf)|*.pdf";
                string safeName = (session.Title ?? "课件").Trim();
                foreach (char c in Path.GetInvalidFileNameChars()) safeName = safeName.Replace(c, '_');
                if (safeName.EndsWith(".pdf", StringComparison.OrdinalIgnoreCase))
                    safeName = safeName.Substring(0, safeName.Length - 4).Trim();
                if (string.IsNullOrWhiteSpace(safeName)) safeName = "课件";
                sfd.FileName = safeName + ".pdf";
                if (sfd.ShowDialog(this) != DialogResult.OK) return;

                try
                {
                    UpdateUIState("正在生成 PDF（" + files.Count + " 页）...");
                    Application.DoEvents();
                    long bytes = PdfBuilder.BuildFromFiles(files, sfd.FileName);
                    session.ExportedPdfPath = sfd.FileName;
                    session.Title = Path.GetFileNameWithoutExtension(sfd.FileName);
                    SessionStore.SaveMeta(session);

                    string extra = "";
                    if (_chkAutoClean.Checked && bytes > 0)
                    {
                        long freed = SessionStore.ClearImageCache(session);
                        if (_activeSession != null && string.Equals(session.FolderPath, _activeSession.FolderPath, StringComparison.OrdinalIgnoreCase))
                            _pages.Clear();
                        extra = "，并已自动清理 " + FormatSize(freed) + " 临时缓存";
                    }

                    ReloadCatalog();
                    UpdateUIState(string.Format("导出成功！{0} 页，{1}{2}", files.Count, FormatSize(bytes), extra));
                    Process.Start("explorer.exe", "/select,\"" + sfd.FileName + "\"");
                }
                catch (Exception ex)
                {
                    MessageBox.Show(this, "导出 PDF 失败：" + ex.Message, "错误", MessageBoxButtons.OK, MessageBoxIcon.Error);
                }
            }
        }

        private void ExportActivePdf()
        {
            if (_pages.Count == 0) return;
            SyncActiveSessionMeta();
            var files = new List<string>();
            foreach (var p in _pages) files.Add(p.FilePath);
            ExportSessionToPdf(_activeSession, files);
        }

        private void PreviewActiveSession()
        {
            if (_pages.Count == 0) return;
            var files = new List<string>();
            foreach (var p in _pages) files.Add(p.FilePath);
            using (var pv = new SlidePreviewForm(_activeSession.Title, files, delIdx =>
            {
                if (delIdx >= 0 && delIdx < _pages.Count)
                {
                    string fp = _pages[delIdx].FilePath;
                    _pages.RemoveAt(delIdx);
                    try { if (File.Exists(fp)) File.Delete(fp); } catch { }
                    _auditCursor = Math.Min(_auditCursor, _pages.Count);
                    ReloadCatalog();
                    UpdateUIState(string.Format("已在预览中删除第 {0} 页，剩余 {1} 页。", delIdx + 1, _pages.Count));
                }
            }, _scale))
            {
                pv.ShowDialog(this);
            }
        }

        private void PreviewSelectedCatalogSession()
        {
            var sel = SelectedCatalogSession();
            if (sel == null || sel.PageFiles == null || sel.PageFiles.Count == 0) return;
            bool isActive = (_activeSession != null && string.Equals(sel.FolderPath, _activeSession.FolderPath, StringComparison.OrdinalIgnoreCase));
            if (isActive && _pages.Count > 0)
            {
                PreviewActiveSession();
                return;
            }
            using (var pv = new SlidePreviewForm(sel.Title, sel.PageFiles, delIdx =>
            {
                if (delIdx >= 0 && delIdx < sel.PageFiles.Count)
                {
                    string fp = sel.PageFiles[delIdx];
                    sel.PageFiles.RemoveAt(delIdx);
                    try { if (File.Exists(fp)) File.Delete(fp); } catch { }
                    sel.PageCount = sel.PageFiles.Count;
                    sel.CacheBytes = SessionStore.MeasureCacheBytes(sel.FolderPath);
                    SessionStore.SaveMeta(sel);
                    ReloadCatalog();
                    UpdateUIState(string.Format("已在预览中删除「{0}」的第 {1} 页，剩余 {2} 页。", sel.Title, delIdx + 1, sel.PageCount));
                }
            }, _scale))
            {
                pv.ShowDialog(this);
            }
        }

        private void ExportSelectedCatalogSession()
        {
            var targets = GetTargetCatalogSessions();
            if (targets.Count == 0) return;
            if (targets.Count == 1)
            {
                ExportSessionToPdf(targets[0], targets[0].PageFiles);
                return;
            }

            var valid = new List<CatalogSession>();
            foreach (var s in targets)
            {
                if (s.PageFiles != null && s.PageFiles.Count > 0) valid.Add(s);
            }
            if (valid.Count == 0)
            {
                MessageBox.Show(this, "所选记录的图像缓存均已清理，没有可重新导出的页面。", "批量导出 PDF", MessageBoxButtons.OK, MessageBoxIcon.Information);
                return;
            }

            using (var fbd = new FolderBrowserDialog { Description = string.Format("选择批量导出 {0} 份 PDF 的目标文件夹：", valid.Count), SelectedPath = _baseDir, ShowNewFolderButton = true })
            {
                if (fbd.ShowDialog(this) != DialogResult.OK || string.IsNullOrEmpty(fbd.SelectedPath)) return;
                string outDir = fbd.SelectedPath;
                int okCnt = 0;
                long totalPdfBytes = 0;
                long totalFreed = 0;
                var errors = new List<string>();

                for (int i = 0; i < valid.Count; i++)
                {
                    var sess = valid[i];
                    string safeName = (sess.Title ?? "课件").Trim();
                    foreach (char c in Path.GetInvalidFileNameChars()) safeName = safeName.Replace(c, '_');
                    if (safeName.EndsWith(".pdf", StringComparison.OrdinalIgnoreCase))
                        safeName = safeName.Substring(0, safeName.Length - 4).Trim();
                    if (string.IsNullOrWhiteSpace(safeName)) safeName = "课件_" + (i + 1);

                    string outPdf = Path.Combine(outDir, safeName + ".pdf");
                    int suffix = 2;
                    while (File.Exists(outPdf) && !string.Equals(outPdf, sess.ExportedPdfPath, StringComparison.OrdinalIgnoreCase))
                    {
                        outPdf = Path.Combine(outDir, string.Format("{0}_{1}.pdf", safeName, suffix));
                        suffix++;
                    }

                    try
                    {
                        UpdateUIState(string.Format("正在批量导出 ({0}/{1})：「{2}」...", i + 1, valid.Count, sess.Title));
                        Application.DoEvents();
                        long b = PdfBuilder.BuildFromFiles(sess.PageFiles, outPdf);
                        sess.ExportedPdfPath = outPdf;
                        SessionStore.SaveMeta(sess);
                        totalPdfBytes += b;
                        okCnt++;

                        if (_chkAutoClean.Checked && b > 0)
                        {
                            totalFreed += SessionStore.ClearImageCache(sess);
                            if (_activeSession != null && string.Equals(sess.FolderPath, _activeSession.FolderPath, StringComparison.OrdinalIgnoreCase))
                                _pages.Clear();
                        }
                    }
                    catch (Exception ex)
                    {
                        errors.Add(sess.Title + ": " + ex.Message);
                    }
                }

                ReloadCatalog();
                string cleanMsg = totalFreed > 0 ? ("，自动释放缓存 " + FormatSize(totalFreed)) : "";
                UpdateUIState(string.Format("批量导出完成！成功 {0}/{1} 份（共 {2}{3}）", okCnt, valid.Count, FormatSize(totalPdfBytes), cleanMsg));
                if (errors.Count > 0)
                    MessageBox.Show(this, "部分课件导出失败：\n" + string.Join("\n", errors.ToArray()), "批量导出提示", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                try { Process.Start("explorer.exe", "\"" + outDir + "\""); } catch { }
            }
        }

        private void ExportRangeSelectedCatalogSession()
        {
            var sel = SelectedCatalogSession();
            if (sel == null || sel.PageFiles == null || sel.PageFiles.Count == 0) return;
            int maxP = sel.PageFiles.Count;

            using (var dlg = new Form { Text = "选页导出 PDF（拆分课件）", FormBorderStyle = FormBorderStyle.FixedDialog, StartPosition = FormStartPosition.CenterParent, ClientSize = new Size(S(360), S(124)), MaximizeBox = false, MinimizeBox = false, TopMost = true })
            {
                var lb = new Label { Text = string.Format("共 {0} 页，请输入起止页码（例如 1-127 或 128-221）：", maxP), Left = S(14), Top = S(12), Width = S(332), Height = S(22), Font = new Font("Microsoft YaHei", 8.8f) };
                var tb = new TextBox { Text = "1-" + maxP, Left = S(14), Top = S(38), Width = S(332), Font = new Font("Microsoft YaHei", 9.5f) };
                var ok = new Button { Text = "导出该范围", DialogResult = DialogResult.OK, Left = S(162), Top = S(78), Width = S(96), Height = S(30) };
                var ca = new Button { Text = "取消", DialogResult = DialogResult.Cancel, Left = S(268), Top = S(78), Width = S(78), Height = S(30) };
                dlg.Controls.AddRange(new Control[] { lb, tb, ok, ca });
                dlg.AcceptButton = ok; dlg.CancelButton = ca;

                if (dlg.ShowDialog(this) != DialogResult.OK) return;
                var m = Regex.Match(tb.Text.Trim(), @"^(\d+)\s*[-~到至]\s*(\d+)$");
                if (!m.Success)
                {
                    MessageBox.Show(this, "格式不正确，请输入类似 128-221 的起止页码。", "提示", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                    return;
                }
                int fromP = int.Parse(m.Groups[1].Value, CultureInfo.InvariantCulture);
                int toP = int.Parse(m.Groups[2].Value, CultureInfo.InvariantCulture);
                if (fromP < 1 || toP > maxP || fromP > toP)
                {
                    MessageBox.Show(this, string.Format("页码超出范围（有效范围 1 到 {0}）。", maxP), "提示", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                    return;
                }
                var subFiles = sel.PageFiles.GetRange(fromP - 1, toP - fromP + 1);
                var tempSession = new CatalogSession
                {
                    FolderPath = sel.FolderPath,
                    Title = string.Format("{0}_第{1}-{2}页", sel.Title, fromP, toP),
                    ExportedPdfPath = sel.ExportedPdfPath
                };
                using (var sfd = new SaveFileDialog())
                {
                    sfd.InitialDirectory = !string.IsNullOrEmpty(sel.ExportedPdfPath) && Directory.Exists(Path.GetDirectoryName(sel.ExportedPdfPath))
                        ? Path.GetDirectoryName(sel.ExportedPdfPath)
                        : _baseDir;
                    sfd.Filter = "PDF 文件 (*.pdf)|*.pdf";
                    sfd.FileName = string.Format("{0}-{1}页.pdf", tempSession.Title, subFiles.Count);
                    if (sfd.ShowDialog(this) != DialogResult.OK) return;
                    try
                    {
                        UpdateUIState(string.Format("正在拆分导出第 {0}-{1} 页（共 {2} 页）...", fromP, toP, subFiles.Count));
                        Application.DoEvents();
                        long bytes = PdfBuilder.BuildFromFiles(subFiles, sfd.FileName);
                        UpdateUIState(string.Format("拆分导出成功！第 {0}-{1} 页（{2} 页，{3}）", fromP, toP, subFiles.Count, FormatSize(bytes)));
                        Process.Start("explorer.exe", "/select,\"" + sfd.FileName + "\"");
                    }
                    catch (Exception ex)
                    {
                        MessageBox.Show(this, "拆分导出失败：" + ex.Message, "错误", MessageBoxButtons.OK, MessageBoxIcon.Error);
                    }
                }
            }
        }

        private void RenameSelectedCatalogSession()
        {
            var sel = SelectedCatalogSession();
            if (sel == null) return;
            using (var dlg = new Form { Text = "重命名课件", FormBorderStyle = FormBorderStyle.FixedDialog, StartPosition = FormStartPosition.CenterParent, ClientSize = new Size(S(340), S(104)), MaximizeBox = false, MinimizeBox = false, TopMost = true })
            {
                var tb = new TextBox { Text = sel.Title, Left = S(14), Top = S(16), Width = S(312), Font = new Font("Microsoft YaHei", 9.5f) };
                var ok = new Button { Text = "确定", DialogResult = DialogResult.OK, Left = S(164), Top = S(56), Width = S(76), Height = S(30) };
                var ca = new Button { Text = "取消", DialogResult = DialogResult.Cancel, Left = S(250), Top = S(56), Width = S(76), Height = S(30) };
                dlg.Controls.AddRange(new Control[] { tb, ok, ca });
                dlg.AcceptButton = ok; dlg.CancelButton = ca;
                if (dlg.ShowDialog(this) == DialogResult.OK && !string.IsNullOrWhiteSpace(tb.Text))
                {
                    sel.Title = tb.Text.Trim();
                    SessionStore.SaveMeta(sel);
                    if (_activeSession != null && string.Equals(sel.FolderPath, _activeSession.FolderPath, StringComparison.OrdinalIgnoreCase))
                        _activeSession.Title = sel.Title;
                    ReloadCatalog();
                    UpdateUIState("已重命名为「" + sel.Title + "」");
                }
            }
        }

        private void OpenSelectedPdfLocation()
        {
            var sel = SelectedCatalogSession();
            if (sel == null || string.IsNullOrEmpty(sel.ExportedPdfPath) || !File.Exists(sel.ExportedPdfPath)) return;
            Process.Start("explorer.exe", "/select,\"" + sel.ExportedPdfPath + "\"");
        }

        private void CleanSelectedCatalogCache()
        {
            var targets = GetTargetCatalogSessions();
            var cleanable = new List<CatalogSession>();
            long totalEst = 0;
            int unexportedCnt = 0;
            foreach (var s in targets)
            {
                if (s.CacheBytes > 0)
                {
                    cleanable.Add(s);
                    totalEst += s.CacheBytes;
                    if (string.IsNullOrEmpty(s.ExportedPdfPath)) unexportedCnt++;
                }
            }
            if (cleanable.Count == 0) return;

            string warn;
            if (cleanable.Count == 1)
            {
                var sel = cleanable[0];
                warn = string.IsNullOrEmpty(sel.ExportedPdfPath)
                    ? string.Format("注意：「{0}」尚未导出 PDF！\n清理缓存将删除临时图片且无法再生成 PDF，确定清理？", sel.Title)
                    : string.Format("清理「{0}」的 {1} 临时图片缓存？\n（已导出的 PDF 文件保留，目录中仅留约 0.5 KB 导出记录）", sel.Title, FormatSize(sel.CacheBytes));
            }
            else
            {
                warn = string.Format("将清理所选 {0} 份任务的临时图片缓存（共 {1}）。", cleanable.Count, FormatSize(totalEst));
                if (unexportedCnt > 0)
                    warn += string.Format("\n\n⚠ 注意：其中有 {0} 份【尚未导出 PDF】，清理后无法再导出！", unexportedCnt);
                warn += "\n（已导出的 PDF 文件不受影响）确定清理吗？";
            }
            if (MessageBox.Show(this, warn, "清理缓存", MessageBoxButtons.YesNo, unexportedCnt > 0 ? MessageBoxIcon.Warning : MessageBoxIcon.Question) != DialogResult.Yes) return;

            long freed = 0;
            foreach (var s in cleanable)
            {
                freed += SessionStore.ClearImageCache(s);
                if (_activeSession != null && string.Equals(s.FolderPath, _activeSession.FolderPath, StringComparison.OrdinalIgnoreCase))
                {
                    _pages.Clear();
                    _state = RecState.Idle;
                }
            }
            ReloadCatalog();
            int remDirs, remFiles;
            long remBytes = SessionStore.MeasureTotalDiskBytes(_capturesRoot, out remDirs, out remFiles);
            UpdateUIState(string.Format("已清理 {0} 份图片缓存（释放 {1}）｜{2}实测剩余 {3}",
                cleanable.Count, FormatSize(freed), GetCacheDriveLabel(), FormatSize(remBytes)));
        }

        private void CleanAllExportedCaches()
        {
            long est = 0; int cnt = 0;
            foreach (var s in _catalog)
                if (!string.IsNullOrEmpty(s.ExportedPdfPath) && s.CacheBytes > 0) { est += s.CacheBytes; cnt++; }
            string activeKeep = (_activeSession != null && _pages.Count > 0) ? _activeSession.FolderPath : "";
            int pruned = SessionStore.PruneEmptyOrphans(_capturesRoot, activeKeep, id => _bridge != null && _bridge.IsSessionInFlight(id));
            if (cnt == 0)
            {
                ReloadCatalog();
                int d0, f0;
                long r0 = SessionStore.MeasureTotalDiskBytes(_capturesRoot, out d0, out f0);
                MessageBox.Show(this,
                    string.Format("当前没有可清理的「已导出」图片缓存。\n{0}\n缓存路径：{1}\n当前实测总占用：{2}（{3} 个文件）",
                        pruned > 0 ? string.Format("（已顺带自动清除 {0} 个空壳残留文件夹）", pruned) : "",
                        _capturesRoot, FormatSize(r0), f0),
                    "存储管理", MessageBoxButtons.OK, MessageBoxIcon.Information);
                return;
            }
            if (MessageBox.Show(this, string.Format("将清理 {0} 份已导出任务的临时图片，释放 {1}（已导出的 PDF 全部保留），确定吗？", cnt, FormatSize(est)),
                "一键清理已导出缓存", MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return;

            long freed = 0;
            foreach (var s in _catalog)
            {
                if (!string.IsNullOrEmpty(s.ExportedPdfPath) && s.CacheBytes > 0)
                {
                    freed += SessionStore.ClearImageCache(s);
                    if (_activeSession != null && string.Equals(s.FolderPath, _activeSession.FolderPath, StringComparison.OrdinalIgnoreCase))
                    {
                        _pages.Clear(); _state = RecState.Idle;
                    }
                }
            }
            ReloadCatalog();
            int remDirs, remFiles;
            long remBytes = SessionStore.MeasureTotalDiskBytes(_capturesRoot, out remDirs, out remFiles);
            UpdateUIState(string.Format("已清理 {0} 份已导出缓存（释放 {1}）｜{2}实测剩余 {3}",
                cnt, FormatSize(freed), GetCacheDriveLabel(), FormatSize(remBytes)));
        }

        private void DeleteSelectedCatalogSession()
        {
            var targets = GetTargetCatalogSessions();
            if (targets.Count == 0) return;

            long estBytes = 0;
            int unexported = 0;
            foreach (var s in targets)
            {
                estBytes += s.CacheBytes;
                if (string.IsNullOrEmpty(s.ExportedPdfPath)) unexported++;
            }

            string prompt = (targets.Count == 1)
                ? string.Format("彻底删除目录记录「{0}」及其整个缓存文件夹（{1}）？\n（已导出的 PDF 文件不受影响）", targets[0].Title, FormatSize(targets[0].CacheBytes))
                : string.Format("彻底删除所选的 {0} 份目录记录及其全部缓存文件夹（共 {1}）？{2}\n（已导出的 PDF 文件不受影响）",
                    targets.Count,
                    FormatSize(estBytes),
                    unexported > 0 ? string.Format("\n⚠ 其中包含 {0} 份尚未导出 PDF 的任务！", unexported) : "");

            if (MessageBox.Show(this, prompt, "彻底删除确认", MessageBoxButtons.YesNo, MessageBoxIcon.Warning) != DialogResult.Yes) return;

            bool resetActive = false;
            long totalFreed = 0;
            int okCnt = 0;
            var failed = new List<string>();

            // Clear selection/checks before removal
            _updatingCatalogList = true;
            foreach (ListViewItem it in _lvCatalog.Items) { it.Checked = false; it.Selected = false; }
            _updatingCatalogList = false;

            foreach (var s in targets)
            {
                if (_bridge != null) _bridge.ForgetSession(s.Id);
                if (_activeSession != null && string.Equals(s.FolderPath, _activeSession.FolderPath, StringComparison.OrdinalIgnoreCase))
                {
                    _pages.Clear();
                    resetActive = true;
                }
                long freedOne;
                string err;
                if (SessionStore.HardDeleteFolder(s.FolderPath, out freedOne, out err))
                {
                    totalFreed += freedOne;
                    okCnt++;
                }
                else
                {
                    failed.Add(s.Title + "（" + err + "）");
                }
            }

            if (resetActive) CreateFreshActiveSession("课件_" + DateTime.Now.ToString("HHmm"));
            ReloadCatalog();

            int remDirs, remFiles;
            long remBytes = SessionStore.MeasureTotalDiskBytes(_capturesRoot, out remDirs, out remFiles);
            string remText = (remBytes == 0 && remFiles == 0)
                ? "0 B（0 个残留文件，已100%清空）"
                : string.Format("{0}（剩余 {1} 份记录）", FormatSize(remBytes), _catalog.Count);

            UpdateUIState(string.Format("已彻底删除 {0} 份记录，释放 {1}｜{2}缓存目录实测剩余 {3}",
                okCnt, FormatSize(totalFreed), GetCacheDriveLabel(), remText));

            if (failed.Count > 0)
            {
                MessageBox.Show(this, "以下目录因文件被其他程序占用未完全删除：\n" + string.Join("\n", failed.ToArray()),
                    "删除校验告警", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
        }

        private void UpdatePickButtonText()
        {
            int idx = _cmbMode.SelectedIndex;
            if (idx == 0) _btnPickPt.Text = _clickPt.IsEmpty ? "设翻页点" : "重设点✓";
            else if (idx == 5) _btnPickPt.Text = _clickPt.IsEmpty ? "设滚轮点" : "重设点✓";
            else _btnPickPt.Text = "点课件锁定";
        }

        private void InitTrayIcon()
        {
            using (var bmp = new Bitmap(32, 32))
            using (var g = Graphics.FromImage(bmp))
            {
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.Clear(Color.Transparent);
                using (var bg = new SolidBrush(Color.FromArgb(9, 138, 120)))
                    g.FillEllipse(bg, 1, 1, 30, 30);
                using (var font = new Font("Microsoft YaHei", 14f, FontStyle.Bold, GraphicsUnit.Pixel))
                using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
                    g.DrawString("课", font, Brushes.White, new RectangleF(0, 1, 32, 31), sf);
                IntPtr hIcon = bmp.GetHicon();
                try
                {
                    using (var tmp = Icon.FromHandle(hIcon))
                        _appIcon = (Icon)tmp.Clone();
                }
                finally
                {
                    Native.DestroyIcon(hIcon);
                }
            }
            this.Icon = _appIcon;

            _trayMenu = new ContextMenuStrip();
            _trayMenu.Items.Add("显示 / 隐藏控制台 (F9)", null, (s, e) => ToggleTrayVisibility());
            _trayMenu.Items.Add("切换窗口置顶", null, (s, e) => ToggleTopMost());
            _trayMenu.Items.Add(new ToolStripSeparator());
            _trayMenu.Items.Add("退出程序", null, (s, e) => TryCloseForm());

            _trayIcon = new NotifyIcon
            {
                Icon = _appIcon,
                Text = "课件录屏翻页 6.5（后台运行中 · 点任务栏图标或按 F9 恢复）",
                ContextMenuStrip = _trayMenu,
                Visible = true
            };
            _trayIcon.MouseClick += (s, e) => { if (e.Button == MouseButtons.Left) RestoreFromTray(); };
            _trayIcon.DoubleClick += (s, e) => RestoreFromTray();
        }

        private void ToggleTopMost()
        {
            this.TopMost = !this.TopMost;
            if (_btnPin != null)
            {
                _btnPin.Text = this.TopMost ? "置顶" : "普通";
                _btnPin.BackColor = this.TopMost ? ColTeal : ColSoft;
            }
            UpdateUIState(this.TopMost ? "已开启窗口置顶" : "已取消置顶（切去其他软件时会自动退到后面，不挡视频）");
        }

        private void HideToTray()
        {
            // Keep visible on Windows Taskbar so user NEVER loses track of it, while clearing 100% of the screen!
            this.ShowInTaskbar = true;
            this.WindowState = FormWindowState.Minimized;
        }

        private void RestoreFromTray()
        {
            this.ShowInTaskbar = true;
            if (!this.Visible) this.Show();
            if (this.WindowState == FormWindowState.Minimized) this.WindowState = FormWindowState.Normal;
            this.Activate();
            ReloadCatalog();
        }

        private void ToggleTrayVisibility()
        {
            if (this.Visible && this.WindowState != FormWindowState.Minimized) HideToTray();
            else RestoreFromTray();
        }

        private void OnHotkeyTick(object sender, EventArgs e)
        {
            bool f8 = Native.IsKeyDown(0x77);
            bool f9 = Native.IsKeyDown(0x78);
            bool esc = Native.IsKeyDown(0x1B);
            if (f8 && !_f8WasDown)
                if (_state == RecState.Recording || _state == RecState.Resumed || _state == RecState.Paused) ToggleStartPauseResume();
            if (f9 && !_f9WasDown)
                ToggleTrayVisibility();
            if (esc && !_escWasDown)
                if (_state == RecState.Recording || _state == RecState.Resumed) RequestPause("已按 Esc 暂停（点「▶ 继续」或按 F8 恢复）");
            _f8WasDown = f8; _f9WasDown = f9; _escWasDown = esc;
        }

        private void SafeUI(Action a) { if (this.IsDisposed || !this.IsHandleCreated) return; if (this.InvokeRequired) this.BeginInvoke(a); else a(); }

        private void RefreshCounter()
        {
            int total = (int)_numTotal.Value;
            if (_auditMode && (_state == RecState.Recording || _state == RecState.Resumed || _auditSlideNum > 0))
                _lblCount.Text = string.Format("查{0}/{1} · 共{2}页(+{3})", _auditSlideNum, total, _pages.Count, _auditInserted);
            else
                _lblCount.Text = string.Format("已收 {0} / {1} 页", _pages.Count, total);
        }

        private void UpdateUIState(string info)
        {
            RefreshCounter();
            bool running = (_state == RecState.Recording || _state == RecState.Resumed);
            switch (_state)
            {
                case RecState.Idle:      _lblState.Text = "待开始"; _lblState.BackColor = ColBlue;  _btnMain.Text = _auditMode ? "▶ 开始检查" : "▶ 开始"; _btnMain.BackColor = _auditMode ? ColPurple : ColTeal; break;
                case RecState.Recording: _lblState.Text = _auditMode ? "检查中" : "录制中"; _lblState.BackColor = ColGreen; _btnMain.Text = "⏸ 暂停"; _btnMain.BackColor = ColAmber; break;
                case RecState.Paused:    _lblState.Text = "已暂停"; _lblState.BackColor = ColAmber; _btnMain.Text = "▶ 继续"; _btnMain.BackColor = ColGreen; break;
                case RecState.Resumed:   _lblState.Text = "继续中"; _lblState.BackColor = ColGreen; _btnMain.Text = "⏸ 暂停"; _btnMain.BackColor = ColAmber; break;
                case RecState.Completed: _lblState.Text = "已完成"; _lblState.BackColor = ColTeal;  _btnMain.Text = "▶ 继续"; _btnMain.BackColor = ColGreen; break;
            }
            _btnCrop.Enabled = !running;
            _btnPickPt.Enabled = !running;
            _cmbMode.Enabled = !running;
            _cmbQuality.Enabled = !running;
            _chkAudit.Enabled = !running;
            _btnNewTask.Enabled = !running;
            _btnImport.Enabled = !running;
            _btnDedupe.Enabled = !running && _pages.Count >= 2;
            _btnSnap.Enabled = !running && !_cropRect.IsEmpty;
            SetBtnState(_btnPreview, !running && _pages.Count > 0, Color.FromArgb(24, 118, 152));
            SetBtnState(_btnExport,  !running && _pages.Count > 0, ColBlue);
            if (!string.IsNullOrEmpty(info)) _lblInfo.Text = info;
            UpdatePickButtonText();
            UpdateCatalogButtons();
        }

        private void LockWindowAtPoint(int x, int y)
        {
            IntPtr h = Native.GetRootWindowAt(x, y);
            if (h != IntPtr.Zero && h != this.Handle)
            {
                _targetHwnd = h;
                string title = Native.GetTitle(h);
                if (!string.IsNullOrEmpty(title))
                {
                    _targetPrefix = title.Length >= 6 ? title.Substring(0, 6) : title;
                    string clean = title.Split(new[] { " - ", " — " }, StringSplitOptions.None)[0].Trim();
                    foreach (char c in Path.GetInvalidFileNameChars()) clean = clean.Replace(c, '_');
                    if (!string.IsNullOrEmpty(clean) && !clean.Contains("课件保存助手") && _pages.Count == 0)
                        _activeSession.Title = (clean.Length > 28 ? clean.Substring(0, 28) : clean) + "_" + DateTime.Now.ToString("HHmm");
                }
            }
        }

        private void PickCropRect()
        {
            this.Hide(); Application.DoEvents(); Thread.Sleep(120);
            try
            {
                using (var picker = new ScreenPickerForm(false, "按住鼠标左键拖框选中整张课件（松开确认，Esc 取消）"))
                {
                    if (picker.ShowDialog() == DialogResult.OK && picker.Confirmed)
                    {
                        _cropRect = picker.SelectedRect;
                        picker.Hide(); Application.DoEvents(); Thread.Sleep(50);
                        LockWindowAtPoint(_cropRect.Left + _cropRect.Width / 2, _cropRect.Top + _cropRect.Height / 2);
                        string msg = string.Format("已框选 {0}×{1} px（{2}画质）", _cropRect.Width, _cropRect.Height, QualityLabelFromIndex(_cmbQuality.SelectedIndex));
                        if (_cmbMode.SelectedIndex == 0 && _clickPt.IsEmpty) msg += "；下一步点「设翻页点」点一下 >";
                        else msg += "；可点「▶ 开始」";
                        UpdateUIState(msg);
                    }
                }
            }
            finally { this.Show(); this.Activate(); }
        }

        private void PickFlipPoint()
        {
            string hint = _cmbMode.SelectedIndex == 0 ? "请左键点击课件工具栏的「下一页 >」按钮（Esc 取消）" : "请左键点击课件正文区域（Esc 取消）";
            this.Hide(); Application.DoEvents(); Thread.Sleep(120);
            try
            {
                using (var picker = new ScreenPickerForm(true, hint))
                {
                    if (picker.ShowDialog() == DialogResult.OK && picker.Confirmed)
                    {
                        _clickPt = picker.SelectedPoint;
                        picker.Hide(); Application.DoEvents(); Thread.Sleep(50);
                        LockWindowAtPoint(_clickPt.X, _clickPt.Y);
                        UpdateUIState(string.Format("已锁定翻页点 ({0},{1})", _clickPt.X, _clickPt.Y));
                    }
                }
            }
            finally { this.Show(); this.Activate(); }
        }

        private void ImportExistingPdf()
        {
            using (var ofd = new OpenFileDialog { InitialDirectory = _baseDir, Filter = "PDF 文件 (*.pdf)|*.pdf", Title = "选择要导入补漏/去重的 PDF" })
            {
                if (ofd.ShowDialog(this) != DialogResult.OK) return;
                try
                {
                    UpdateUIState("正在解析 PDF 页面..."); Application.DoEvents();
                    if (_pages.Count > 0) SyncActiveSessionMeta();
                    CreateFreshActiveSession(Path.GetFileNameWithoutExtension(ofd.FileName));
                    var imported = PdfBuilder.ImportJpegsFromPdf(ofd.FileName, _activeSession.FolderPath);
                    if (imported.Count == 0)
                    {
                        MessageBox.Show(this, "未在该 PDF 中找到嵌入式 JPEG 页面。", "提示", MessageBoxButtons.OK, MessageBoxIcon.Information);
                        return;
                    }
                    _pages.AddRange(imported);
                    _fileSeq = _pages.Count + 10;
                    _chkAudit.Checked = true;
                    _state = RecState.Idle;
                    ReloadCatalog();
                    UpdateUIState(string.Format("已导入 {0} 页至新目录项！可先「一键去重」，再从第 1 页点「▶ 开始检查」补漏。", _pages.Count));
                }
                catch (Exception ex) { MessageBox.Show(this, "导入失败：" + ex.Message, "错误", MessageBoxButtons.OK, MessageBoxIcon.Error); }
            }
        }

        private void RunSmartDedupe()
        {
            if (_pages.Count < 2) { UpdateUIState("页数不足 2 页，无需去重。"); return; }
            var copy = new List<CapturedPage>(_pages);
            var removed = AuditHelper.DeduplicatePages(copy);
            if (removed.Count == 0)
            {
                UpdateUIState("智能对齐去重完成：未发现重复页。");
                MessageBox.Show(this, "未发现重复页。", "一键去重", MessageBoxButtons.OK, MessageBoxIcon.Information);
                return;
            }
            string preview = removed.Count <= 15
                ? string.Join("、", removed.ConvertAll(n => "第" + n + "页").ToArray())
                : string.Join("、", removed.GetRange(0, 15).ConvertAll(n => "第" + n + "页").ToArray()) + " 等";
            if (MessageBox.Show(this, string.Format("检测到 {0} 张重复页（{1}），是否删除？\n删除后剩余 {2} 页。", removed.Count, preview, copy.Count),
                "一键去重", MessageBoxButtons.YesNo, MessageBoxIcon.Question) == DialogResult.Yes)
            {
                var keepSet = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                foreach (var p in copy) keepSet.Add(p.FilePath);
                foreach (var p in _pages) if (!keepSet.Contains(p.FilePath)) { try { File.Delete(p.FilePath); } catch { } }
                _pages.Clear(); _pages.AddRange(copy);
                _auditCursor = Math.Min(_auditCursor, _pages.Count);
                ReloadCatalog();
                UpdateUIState(string.Format("已删除 {0} 张重复页，剩余 {1} 页。", removed.Count, _pages.Count));
            }
        }

        private Bitmap SafeCaptureCrop()
        {
            bool overlaps = false;
            if (!this.IsDisposed && this.IsHandleCreated)
            {
                this.Invoke((Action)(() =>
                {
                    overlaps = this.Visible && _cropRect.IntersectsWith(this.Bounds);
                    if (overlaps) { this.Opacity = 0.0; Application.DoEvents(); }
                }));
            }
            if (overlaps) Thread.Sleep(35);
            try { return ImageHelper.CaptureRect(_cropRect); }
            finally
            {
                if (overlaps && !this.IsDisposed && this.IsHandleCreated)
                    this.Invoke((Action)(() => { this.Opacity = 0.96; Application.DoEvents(); }));
            }
        }

        private CapturedPage SaveBitmapAt(Bitmap bmp, byte[] sig, int insertIndex, QualityTier tier)
        {
            _fileSeq++;
            string path = ImageHelper.SaveSlide(bmp, _activeSession.FolderPath, _fileSeq, tier);
            var page = new CapturedPage { FilePath = path, Width = bmp.Width, Height = bmp.Height, Signature = sig };
            if (insertIndex < 0 || insertIndex >= _pages.Count) _pages.Add(page);
            else _pages.Insert(insertIndex, page);
            SyncActiveSessionMeta();
            return page;
        }

        private void ManualSnapOne()
        {
            if (_cropRect.IsEmpty) { UpdateUIState("请先点「框选课件」选中课件区域。"); return; }
            var tier = CurrentQualityTier();
            using (var bmp = SafeCaptureCrop())
            {
                byte[] sig = SlideComparer.ExtractSignature(bmp);
                if (_auditMode)
                {
                    int idx = AuditHelper.FindAuditMatch(_pages, sig, _auditCursor);
                    if (idx >= 0) { UpdateUIState(string.Format("当前页已在第 {0} 页位置，无需重复补拍。", idx + 1)); return; }
                    SaveBitmapAt(bmp, sig, _auditCursor, tier);
                    _auditCursor++; _auditInserted++;
                    ReloadCatalog();
                    UpdateUIState(string.Format("已补拍并插入第 {0} 页位置（共 {1} 页）", _auditCursor, _pages.Count));
                }
                else
                {
                    SaveBitmapAt(bmp, sig, -1, tier);
                    ReloadCatalog();
                    UpdateUIState(string.Format("已手动补拍第 {0} 页（共 {0} / {1} 页）", _pages.Count, (int)_numTotal.Value));
                }
            }
        }

        private void RequestPause(string reason)
        {
            _pauseRequested = true;
            _state = RecState.Paused;
            SafeUI(() => { ReloadCatalog(); UpdateUIState(reason); });
        }

        private void ToggleStartPauseResume()
        {
            if (_state == RecState.Recording || _state == RecState.Resumed)
            {
                RequestPause("已暂停（点「▶ 继续」或按 F8 恢复，也可点「☰ 目录」或直接导出）");
                return;
            }
            if (_cropRect.IsEmpty) { UpdateUIState("请先点「框选课件」选中幻灯片区域！"); return; }
            int mode = _cmbMode.SelectedIndex;
            if ((mode == 0 || mode == 5) && _clickPt.IsEmpty)
            {
                UpdateUIState(mode == 0 ? "请先点「设翻页点」点一下下一页 > 按钮！" : "请先点「设滚轮点」点一下课件中央！");
                return;
            }
            if (_targetHwnd == IntPtr.Zero) LockWindowAtPoint(_cropRect.Left + _cropRect.Width / 2, _cropRect.Top + _cropRect.Height / 2);

            bool isResume = (_state == RecState.Paused);
            if (!isResume && _auditMode) { _auditCursor = 0; _auditSlideNum = 0; _auditInserted = 0; _auditSkipped = 0; }
            else if (!_auditMode && _pages.Count > 0 && (_state == RecState.Completed || _pages.Count >= (int)_numTotal.Value))
            {
                var ans = MessageBox.Show(this,
                    string.Format("当前任务「{0}」已有 {1} 页。\n\n· 点「是」：归档当前课件并【新建下一份】开始扫新课件（推荐，避免两份混在一起）\n· 点「否」：继续追加录制到当前课件末尾\n· 点「取消」：先不开始", _activeSession.Title, _pages.Count),
                    "防止两份课件合并", MessageBoxButtons.YesNoCancel, MessageBoxIcon.Question);
                if (ans == DialogResult.Cancel) return;
                if (ans == DialogResult.Yes)
                {
                    StartNewNextSession();
                    isResume = false;
                }
                else
                {
                    isResume = true;
                    if (_pages.Count >= (int)_numTotal.Value)
                        _numTotal.Value = Math.Min(_numTotal.Maximum, _pages.Count + 10);
                }
            }
            else if (!_auditMode && _pages.Count > 0 && _state != RecState.Idle)
            {
                isResume = true;
            }

            _pauseRequested = false; _stopRequested = false;
            _state = isResume ? RecState.Resumed : RecState.Recording;
            UpdateUIState(isResume
                ? (_auditMode ? "继续中：继续快速检查补漏..." : "继续中：正在切回课件继续自动翻页...")
                : (_auditMode ? "检查中：从第 1 页起自动跳过已收页、补插漏页..." : "录制中：静音同步翻页录制..."));

            if (_worker != null && _worker.IsAlive) _worker.Join(600);
            bool runAudit = _auditMode;
            _worker = new Thread(() => { if (runAudit) RunQuickAuditLoop(isResume); else RunCaptureLoop(isResume); });
            _worker.IsBackground = true;
            _worker.Start();
        }

        private bool IsTargetForeground()
        {
            if (_targetHwnd == IntPtr.Zero) return true;
            IntPtr fg = Native.GetForegroundWindow();
            if (fg != _targetHwnd) return false;
            string t = Native.GetTitle(fg);
            if (!string.IsNullOrEmpty(_targetPrefix) && t.Length >= _targetPrefix.Length && !t.StartsWith(_targetPrefix)) return false;
            return true;
        }

        private bool SendFlip(int mode)
        {
            if (mode == 0) return Native.LeftClickAt(_clickPt.X, _clickPt.Y) > 0;
            if (mode == 1) return Native.PressKey(0x22) > 0;
            if (mode == 2) return Native.PressKey(0x28) > 0;
            if (mode == 3) return Native.PressKey(0x27) > 0;
            if (mode == 4) return Native.PressKey(0x20) > 0;
            if (mode == 5) return Native.WheelDownAt(_clickPt.X, _clickPt.Y) > 0;
            return false;
        }

        private bool SleepInterruptible(int ms)
        {
            int waited = 0;
            while (waited < ms) { if (_pauseRequested || _stopRequested) return false; Thread.Sleep(50); waited += 50; }
            return true;
        }

        private bool WaitForChangedAndStable(byte[] prevSig, double minWaitSec, int stableMsNeed, out Bitmap finalBmp, out byte[] finalSig)
        {
            finalBmp = null; finalSig = null;
            var sw = Stopwatch.StartNew();
            int minWaitMs = (int)Math.Round(minWaitSec * 1000.0);
            int maxWaitMs = minWaitMs + 3500;
            byte[] lastSampleSig = null; long stableStartMs = -1; bool sawChange = false;
            if (!SleepInterruptible(Math.Min(250, minWaitMs))) return false;

            while (sw.ElapsedMilliseconds < maxWaitMs)
            {
                if (_pauseRequested || _stopRequested) return false;
                Bitmap bmp = SafeCaptureCrop();
                byte[] sig = SlideComparer.ExtractSignature(bmp);
                double motion = SlideComparer.RawMad(sig, lastSampleSig);
                if (SlideComparer.IsChangedPage(sig, prevSig))
                {
                    sawChange = true;
                    if (lastSampleSig == null || motion > 0.85) stableStartMs = sw.ElapsedMilliseconds;
                    lastSampleSig = sig;
                    if (sw.ElapsedMilliseconds >= minWaitMs && stableStartMs >= 0 && (sw.ElapsedMilliseconds - stableStartMs) >= stableMsNeed)
                    {
                        finalBmp = bmp; finalSig = sig; return true;
                    }
                }
                else
                {
                    // Guard against double-clicking while a slow slide is already mid-render (motion > 0.5)!
                    bool midRender = (lastSampleSig != null && motion > 0.5);
                    lastSampleSig = sig;
                    stableStartMs = -1;
                    if (!sawChange && !midRender && sw.ElapsedMilliseconds >= minWaitMs + 1600) { bmp.Dispose(); return false; }
                }
                bmp.Dispose();
                if (!SleepInterruptible(100)) return false;
            }
            if (sawChange) { finalBmp = SafeCaptureCrop(); finalSig = SlideComparer.ExtractSignature(finalBmp); return true; }
            return false;
        }

        private void RunQuickAuditLoop(bool isResume)
        {
            try
            {
                int mode = 0; double waitSec = 1.5; int total = 127; QualityTier tier = QualityTier.Ultra;
                this.Invoke((Action)(() => { mode = _cmbMode.SelectedIndex; waitSec = (double)_numWait.Value; total = (int)_numTotal.Value; tier = CurrentQualityTier(); }));
                if (_targetHwnd != IntPtr.Zero) { Native.BringToFront(_targetHwnd); if (!SleepInterruptible(350)) return; }

                byte[] lastScreenSig = null;
                using (var bmp = SafeCaptureCrop())
                {
                    byte[] sig = SlideComparer.ExtractSignature(bmp);
                    lastScreenSig = sig;
                    if (!isResume || _auditSlideNum == 0) _auditSlideNum = 1;
                    ProcessAuditFrame(bmp, sig, total, tier);
                }

                while (!_pauseRequested && !_stopRequested)
                {
                    this.Invoke((Action)(() => { total = (int)_numTotal.Value; waitSec = (double)_numWait.Value; mode = _cmbMode.SelectedIndex; tier = CurrentQualityTier(); }));
                    if (_auditSlideNum >= total)
                    {
                        _state = RecState.Completed;
                        SafeUI(() => { ReloadCatalog(); UpdateUIState(string.Format("快速检查完成！跳过 {0} 页，补插 {1} 页，共 {2} 页。", _auditSkipped, _auditInserted, _pages.Count)); });
                        return;
                    }
                    if (!IsTargetForeground()) { RequestPause("切离课件窗口，已暂停检查"); return; }

                    SendFlip(mode);
                    Bitmap nextBmp; byte[] nextSig;
                    bool gotNew = WaitForChangedAndStable(lastScreenSig, waitSec, 350, out nextBmp, out nextSig);
                    if (_pauseRequested || _stopRequested) { if (nextBmp != null) nextBmp.Dispose(); return; }
                    if (!gotNew)
                    {
                        if (!IsTargetForeground()) { RequestPause("切离课件窗口，已暂停检查"); return; }
                        SendFlip(mode);
                        gotNew = WaitForChangedAndStable(lastScreenSig, waitSec, 350, out nextBmp, out nextSig);
                    }
                    if (_pauseRequested || _stopRequested) { if (nextBmp != null) nextBmp.Dispose(); return; }
                    if (!gotNew || nextBmp == null) { RequestPause(string.Format("画面未再变化（已查到第 {0} 页，补插 {1} 页），已暂停", _auditSlideNum, _auditInserted)); return; }

                    _auditSlideNum++; lastScreenSig = nextSig;
                    using (nextBmp) { ProcessAuditFrame(nextBmp, nextSig, total, tier); }
                    if (!SleepInterruptible(80)) return;
                }
            }
            catch (Exception ex) { RequestPause("检查异常已暂停：" + ex.Message); }
        }

        private void ProcessAuditFrame(Bitmap bmp, byte[] sig, int total, QualityTier tier)
        {
            string tag = (_state == RecState.Resumed) ? "继续中" : "检查中";
            int matched = AuditHelper.FindAuditMatch(_pages, sig, _auditCursor);
            if (matched >= 0)
            {
                _auditSkipped++;
                if (matched >= _auditCursor) _auditCursor = matched + 1;
                SafeUI(() => UpdateUIState(string.Format("{0}：第 {1}/{2} 页已存在（匹配第{3}页），跳过", tag, _auditSlideNum, total, matched + 1)));
            }
            else
            {
                int pos = Math.Max(0, Math.Min(_auditCursor, _pages.Count));
                SaveBitmapAt(bmp, sig, pos, tier);
                _auditCursor = pos + 1; _auditInserted++;
                SafeUI(() => UpdateUIState(string.Format("{0}：发现漏页！已补插至第 {1} 页（+{2}）", tag, pos + 1, _auditInserted)));
            }
        }

        private void RunCaptureLoop(bool isResume)
        {
            try
            {
                int mode = 0; double waitSec = 1.5; int total = 127; QualityTier tier = QualityTier.Ultra;
                this.Invoke((Action)(() => { mode = _cmbMode.SelectedIndex; waitSec = (double)_numWait.Value; total = (int)_numTotal.Value; tier = CurrentQualityTier(); }));
                if (_targetHwnd != IntPtr.Zero) { Native.BringToFront(_targetHwnd); if (!SleepInterruptible(350)) return; }

                if (_pages.Count == 0)
                {
                    using (var firstBmp = SafeCaptureCrop()) { SaveBitmapAt(firstBmp, SlideComparer.ExtractSignature(firstBmp), -1, tier); }
                    SafeUI(() => UpdateUIState(string.Format("{0}：已保存第 1 页（{1}）...", _state == RecState.Resumed ? "继续中" : "录制中", _activeSession.QualityLabel)));
                }
                else if (isResume)
                {
                    using (var curBmp = SafeCaptureCrop())
                    {
                        byte[] curSig = SlideComparer.ExtractSignature(curBmp);
                        if (SlideComparer.IsChangedPage(curSig, _pages[_pages.Count - 1].Signature))
                        {
                            SaveBitmapAt(curBmp, curSig, -1, tier);
                            SafeUI(() => UpdateUIState(string.Format("继续中：已捕获当前新画面（第 {0} 页）...", _pages.Count)));
                        }
                    }
                }

                while (!_pauseRequested && !_stopRequested)
                {
                    this.Invoke((Action)(() => { total = (int)_numTotal.Value; waitSec = (double)_numWait.Value; mode = _cmbMode.SelectedIndex; tier = CurrentQualityTier(); }));
                    if (_pages.Count >= total)
                    {
                        _state = RecState.Completed;
                        SafeUI(() => { ReloadCatalog(); UpdateUIState(string.Format("全部 {0} 页完成！可直接「导出 PDF」或点「新建下一份」扫下一课。", _pages.Count)); });
                        return;
                    }
                    if (!IsTargetForeground()) { RequestPause("切离课件窗口，已自动暂停（切回点「▶ 继续」）"); return; }

                    byte[] prevSig = _pages[_pages.Count - 1].Signature;
                    string tag = (_state == RecState.Resumed) ? "继续中" : "录制中";
                    SafeUI(() => UpdateUIState(string.Format("{0}：翻到第 {1} / {2} 页（等 {3:0.0}s）...", tag, _pages.Count + 1, total, waitSec)));

                    SendFlip(mode);
                    Bitmap nextBmp; byte[] nextSig;
                    bool gotNew = WaitForChangedAndStable(prevSig, waitSec, 400, out nextBmp, out nextSig);
                    if (_pauseRequested || _stopRequested) { if (nextBmp != null) nextBmp.Dispose(); return; }

                    if (!gotNew)
                    {
                        SafeUI(() => UpdateUIState(string.Format("{0}：画面未变，自动重试翻页一次...", tag)));
                        if (!IsTargetForeground()) { RequestPause("切离课件窗口，已自动暂停"); return; }
                        SendFlip(mode);
                        gotNew = WaitForChangedAndStable(prevSig, waitSec, 400, out nextBmp, out nextSig);
                    }
                    if (_pauseRequested || _stopRequested) { if (nextBmp != null) nextBmp.Dispose(); return; }

                    if (!gotNew || nextBmp == null) { RequestPause(string.Format("连续两次翻页未变化（已收 {0} 页），已暂停", _pages.Count)); return; }

                    using (nextBmp) { SaveBitmapAt(nextBmp, nextSig, -1, tier); }
                    SafeUI(() => UpdateUIState(string.Format("{0}：已同步捕获第 {1} / {2} 页（{3}）", tag, _pages.Count, total, _activeSession.QualityLabel)));
                    if (!SleepInterruptible(80)) return;
                }
            }
            catch (Exception ex) { RequestPause("运行异常已暂停：" + ex.Message); }
        }

        private void TryCloseForm()
        {
            SyncActiveSessionMeta();
            _stopRequested = true; _pauseRequested = true;
            if (_bridge != null) _bridge.Stop();
            // Sweep any unused 0-page empty session folders on exit so C: drive stays spotless
            try
            {
                if (_activeSession != null && _pages.Count == 0 && string.IsNullOrEmpty(_activeSession.ExportedPdfPath))
                {
                    if (Directory.Exists(_activeSession.FolderPath)) Directory.Delete(_activeSession.FolderPath, true);
                }
                SessionStore.PruneEmptyOrphans(_capturesRoot, "", null);
            }
            catch { }
            if (_hotkeyTimer != null) _hotkeyTimer.Stop();
            if (_animTimer != null) _animTimer.Stop();
            if (_toolTip != null) { _toolTip.Dispose(); _toolTip = null; }
            if (_trayIcon != null) { _trayIcon.Visible = false; _trayIcon.Dispose(); _trayIcon = null; }
            if (_trayMenu != null) { _trayMenu.Dispose(); _trayMenu = null; }
            if (_appIcon != null) { _appIcon.Dispose(); _appIcon = null; }
            this.Close();
        }
    }
}
'@

try {
    Add-Type -ReferencedAssemblies @('System.Windows.Forms', 'System.Drawing') -TypeDefinition $csharp -IgnoreWarnings
    [SlideRecorder5.Native]::EnableDpiAwareness()
    [System.Windows.Forms.Application]::EnableVisualStyles()
    [System.Windows.Forms.Application]::SetCompatibleTextRenderingDefault($false)

    # If an existing 6.4+ instance is already running (even minimized), wake it up instead of opening a duplicate!
    $wokeExisting = $false
    try {
        $req = [System.Net.HttpWebRequest]::Create("http://127.0.0.1:19527/api/show")
        $req.Method = "POST"
        $req.Timeout = 450
        $req.ContentLength = 0
        $resp = $req.GetResponse()
        if ($resp.StatusCode -eq [System.Net.HttpStatusCode]::OK) { $wokeExisting = $true }
        $resp.Close()
    } catch { }
    if ($wokeExisting) { exit 0 }

    $baseDir = Split-Path -Parent $MyInvocation.MyCommand.Path
    if (-not $baseDir) { $baseDir = (Get-Location).Path }

    $form = New-Object SlideRecorder5.FloatingRecorderForm($baseDir)
    [System.Windows.Forms.Application]::Run($form)
}
catch {
    [System.Windows.Forms.MessageBox]::Show(
        $_.Exception.ToString(),
        "课件录屏翻页 6.5 启动失败",
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Error
    ) | Out-Null
}
