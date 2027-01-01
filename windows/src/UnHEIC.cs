// UnHEIC for Windows - "Convert to JPEG / PNG" in the File Explorer right-click menu.
//
// One small exe with two jobs:
//   UnHEIC.exe --jpeg|--png <files...>   convert files (used by the classic menu)
//   UnHEIC.exe -Embedding                COM server for the Windows 11 menu
//                                        (IExplorerCommand, started by Explorer)
//
// Written in C# 5 on purpose so it builds with the compiler that ships inside
// Windows (.NET Framework 4.8) - no SDK needed. Decoding is done by Magick.NET
// (bundled libheif), so no HEVC/HEIF Store extensions are required.

using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using ImageMagick;

[assembly: AssemblyTitle("UnHEIC")]
[assembly: AssemblyProduct("UnHEIC")]
[assembly: AssemblyDescription("Convert HEIC and other images to JPEG or PNG from the right-click menu")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]
[assembly: ComVisible(false)]

namespace UnHeic
{
    internal enum Target { Jpeg, Png }

    internal static class Program
    {
        [MTAThread]
        private static int Main(string[] args)
        {
            try
            {
                // COM adds "-Embedding" itself (possibly alongside other arguments),
                // so look for it anywhere rather than expecting an exact command line.
                foreach (string arg in args)
                {
                    if (string.Equals(arg, "-Embedding", StringComparison.OrdinalIgnoreCase)
                     || string.Equals(arg, "/Embedding", StringComparison.OrdinalIgnoreCase))
                    {
                        ComServer.Run();
                        return 0;
                    }
                }

                Target target;
                if (args.Length >= 2 && TryParseTarget(args[0], out target))
                {
                    List<string> files = new List<string>();
                    for (int i = 1; i < args.Length; i++) files.Add(args[i]);
                    bool quiet = Environment.GetEnvironmentVariable("UNHEIC_QUIET") == "1";
                    return Converter.ConvertAll(files, target, !quiet) ? 0 : 1;
                }

                Ui.Info("UnHEIC adds \"Convert to JPEG\" and \"Convert to PNG\" to the right-click menu for images.\n\n"
                      + "Right-click an image in File Explorer to use it.\n\n"
                      + "Command line:  UnHEIC.exe --jpeg|--png <files...>");
                return 2;
            }
            catch (Exception ex)
            {
                Ui.Error(ex.Message);
                return 1;
            }
        }

        private static bool TryParseTarget(string arg, out Target target)
        {
            target = Target.Jpeg;
            string a = arg.TrimStart('-', '/').ToLowerInvariant();
            if (a == "jpeg" || a == "jpg") { target = Target.Jpeg; return true; }
            if (a == "png") { target = Target.Png; return true; }
            return false;
        }
    }

    internal static class Images
    {
        // Keep in sync with the ItemType list in AppxManifest.xml and install.ps1.
        private static readonly HashSet<string> Extensions = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
        {
            ".heic", ".heif", ".hif", ".avif", ".jpg", ".jpeg", ".png", ".webp", ".bmp", ".tif", ".tiff", ".gif"
        };

        public static bool IsImage(string path)
        {
            return Extensions.Contains(Path.GetExtension(path) ?? "");
        }

        public static bool IsAlready(string path, Target target)
        {
            string ext = (Path.GetExtension(path) ?? "").ToLowerInvariant();
            return target == Target.Png ? ext == ".png" : (ext == ".jpg" || ext == ".jpeg");
        }
    }

    internal static class Converter
    {
        /// Converts every file; returns true when all succeeded.
        public static bool ConvertAll(IList<string> files, Target target, bool showErrors)
        {
            List<string> errors = new List<string>();
            ParallelOptions options = new ParallelOptions();
            options.MaxDegreeOfParallelism = Math.Max(1, Math.Min(4, Environment.ProcessorCount / 2));
            Parallel.ForEach(files, options, delegate(string file)
            {
                try
                {
                    Convert(file, target);
                }
                catch (Exception ex)
                {
                    lock (errors) errors.Add(Path.GetFileName(file) + ": " + ex.Message);
                }
            });

            if (errors.Count > 0 && showErrors)
            {
                int shown = Math.Min(errors.Count, 8);
                string text = "Couldn't convert " + errors.Count + (errors.Count == 1 ? " file" : " files") + ":\n\n"
                            + string.Join("\n", errors.GetRange(0, shown).ToArray());
                if (errors.Count > shown) text += "\n… and " + (errors.Count - shown) + " more";
                Ui.Error(text);
            }
            return errors.Count == 0;
        }

        /// Same folder, same name, new extension. Never overwrites: adds " (1)", " (2)", …
        public static string Convert(string source, Target target)
        {
            source = Path.GetFullPath(source);
            if (!File.Exists(source)) throw new FileNotFoundException("File not found.");

            string dir = Path.GetDirectoryName(source);
            string name = Path.GetFileNameWithoutExtension(source);
            string ext = target == Target.Png ? ".png" : ".jpg";
            string temp = Path.Combine(dir, name + "." + Guid.NewGuid().ToString("N").Substring(0, 8) + ".unheic-tmp");

            try
            {
                using (MagickImage image = new MagickImage(source))
                {
                    image.AutoOrient(); // bake in the rotation so every viewer shows it upright
                    if (target == Target.Jpeg)
                    {
                        if (image.HasAlpha)
                        {
                            // JPEG has no transparency: flatten onto white. Called through
                            // reflection because the in-box C# 5 compiler can't bind the
                            // newer generic signature of ColorAlpha directly.
                            typeof(MagickImage).GetMethod("ColorAlpha")
                                .Invoke(image, new object[] { new MagickColor("#FFFFFF") });
                        }
                        image.Quality = 95;
                        image.Write(temp, MagickFormat.Jpeg);
                    }
                    else
                    {
                        image.Write(temp, MagickFormat.Png);
                    }
                }

                // File.Move fails if the destination exists, so this is race-safe
                // even when several conversions pick names at the same time.
                for (int n = 0; ; n++)
                {
                    string dest = Path.Combine(dir, n == 0 ? name + ext : name + " (" + n + ")" + ext);
                    if (File.Exists(dest)) continue;
                    try
                    {
                        File.Move(temp, dest);
                        return dest;
                    }
                    catch (IOException)
                    {
                        if (!File.Exists(dest)) throw;
                    }
                }
            }
            finally
            {
                try { if (File.Exists(temp)) File.Delete(temp); } catch (Exception) { }
            }
        }
    }

    internal static class Ui
    {
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern int MessageBoxW(IntPtr hwnd, string text, string caption, uint type);

        private const uint MB_ICONERROR = 0x10, MB_ICONINFORMATION = 0x40, MB_SETFOREGROUND = 0x10000, MB_TOPMOST = 0x40000;

        public static void Error(string text) { MessageBoxW(IntPtr.Zero, text, "UnHEIC", MB_ICONERROR | MB_SETFOREGROUND | MB_TOPMOST); }
        public static void Info(string text) { MessageBoxW(IntPtr.Zero, text, "UnHEIC", MB_ICONINFORMATION | MB_SETFOREGROUND); }
    }

    // ---------------------------------------------------------------------
    // Windows 11 context menu (IExplorerCommand, out-of-process COM server)
    // ---------------------------------------------------------------------

    internal static class ComServer
    {
        private static long lastActivity = DateTime.UtcNow.Ticks;
        private static int busy;

        public static void Touch() { Interlocked.Exchange(ref lastActivity, DateTime.UtcNow.Ticks); }
        public static void Begin() { Interlocked.Increment(ref busy); }
        public static void End() { Interlocked.Decrement(ref busy); Touch(); }

        public static void Run()
        {
            RegistrationServices services = new RegistrationServices();
            int cookie = services.RegisterTypeForComClients(typeof(ConvertCommand),
                RegistrationClassContext.LocalServer, RegistrationConnectionType.MultipleUse);
            try
            {
                // Stay around while Explorer is using us, then exit so nothing lingers.
                while (true)
                {
                    Thread.Sleep(1000);
                    if (Thread.VolatileRead(ref busy) > 0) continue;
                    long idle = DateTime.UtcNow.Ticks - Interlocked.Read(ref lastActivity);
                    if (idle > TimeSpan.FromSeconds(30).Ticks) break;
                }
            }
            finally
            {
                services.UnregisterTypeForComClients(cookie);
            }
        }
    }

    internal static class Hr
    {
        public const int S_OK = 0, S_FALSE = 1, E_NOTIMPL = unchecked((int)0x80004001), E_FAIL = unchecked((int)0x80004005);
    }

    /// The "Convert to" entry. Must stay in sync with the Clsid in AppxManifest.xml.
    [ComVisible(true)]
    [Guid("6F0B6A0E-3C1B-4B7E-9D52-7A1E5C0D4E11")]
    [ClassInterface(ClassInterfaceType.None)]
    public sealed class ConvertCommand : IExplorerCommand
    {
        private const uint ECS_ENABLED = 0, ECS_HIDDEN = 2;
        private const uint ECF_HASSUBCOMMANDS = 1;

        public int GetTitle(IShellItemArray items, out string name)
        {
            ComServer.Touch();
            name = "Convert to";
            return Hr.S_OK;
        }

        public int GetIcon(IShellItemArray items, out string icon)
        {
            icon = Assembly.GetExecutingAssembly().Location + ",0";
            return Hr.S_OK;
        }

        public int GetToolTip(IShellItemArray items, out string infoTip)
        {
            infoTip = null;
            return Hr.E_NOTIMPL;
        }

        public int GetCanonicalName(out Guid guid)
        {
            guid = typeof(ConvertCommand).GUID;
            return Hr.S_OK;
        }

        public int GetState(IShellItemArray items, bool okToBeSlow, out uint state)
        {
            ComServer.Touch();
            // Only show up when everything selected is an image.
            List<string> paths = ShellItems.Paths(items, 64);
            bool show = paths.Count > 0;
            foreach (string path in paths)
            {
                if (!Images.IsImage(path)) { show = false; break; }
            }
            state = show ? ECS_ENABLED : ECS_HIDDEN;
            return Hr.S_OK;
        }

        public int Invoke(IShellItemArray items, IntPtr bindCtx) { return Hr.E_NOTIMPL; }

        public int GetFlags(out uint flags)
        {
            flags = ECF_HASSUBCOMMANDS;
            return Hr.S_OK;
        }

        public int EnumSubCommands(out IEnumExplorerCommand commands)
        {
            ComServer.Touch();
            commands = new CommandEnumerator(new IExplorerCommand[]
            {
                new FormatCommand(Target.Jpeg, "JPEG", new Guid("6F0B6A0E-3C1B-4B7E-9D52-7A1E5C0D4E12")),
                new FormatCommand(Target.Png, "PNG", new Guid("6F0B6A0E-3C1B-4B7E-9D52-7A1E5C0D4E13"))
            });
            return Hr.S_OK;
        }
    }

    /// "JPEG" / "PNG" inside the flyout.
    [ComVisible(true)]
    [ClassInterface(ClassInterfaceType.None)]
    public sealed class FormatCommand : IExplorerCommand
    {
        private readonly Target target;
        private readonly string title;
        private readonly Guid id;

        internal FormatCommand(Target target, string title, Guid id)
        {
            this.target = target;
            this.title = title;
            this.id = id;
        }

        public int GetTitle(IShellItemArray items, out string name) { name = title; return Hr.S_OK; }
        public int GetIcon(IShellItemArray items, out string icon) { icon = null; return Hr.E_NOTIMPL; }
        public int GetToolTip(IShellItemArray items, out string infoTip) { infoTip = null; return Hr.E_NOTIMPL; }
        public int GetCanonicalName(out Guid guid) { guid = id; return Hr.S_OK; }

        public int GetState(IShellItemArray items, bool okToBeSlow, out uint state)
        {
            ComServer.Touch();
            // Hide "JPEG" when everything selected is already a JPEG (same for PNG).
            state = 0;
            List<string> paths = ShellItems.Paths(items, 64);
            if (paths.Count > 0)
            {
                bool allSame = true;
                foreach (string path in paths)
                {
                    if (!Images.IsAlready(path, target)) { allSame = false; break; }
                }
                if (allSame) state = 2;
            }
            return Hr.S_OK;
        }

        public int Invoke(IShellItemArray items, IntPtr bindCtx)
        {
            // The selection is only valid during this call: copy the paths, return
            // straight away so the menu closes, and convert in the background.
            List<string> all = ShellItems.Paths(items, int.MaxValue);
            List<string> files = new List<string>();
            foreach (string path in all)
            {
                if (Images.IsImage(path) && !Images.IsAlready(path, target)) files.Add(path);
            }
            if (files.Count == 0) return Hr.S_OK;

            Target t = target;
            ComServer.Begin();
            ThreadPool.QueueUserWorkItem(delegate
            {
                try { Converter.ConvertAll(files, t, true); }
                catch (Exception ex) { Ui.Error(ex.Message); }
                finally { ComServer.End(); }
            });
            return Hr.S_OK;
        }

        public int GetFlags(out uint flags) { flags = 0; return Hr.S_OK; }
        public int EnumSubCommands(out IEnumExplorerCommand commands) { commands = null; return Hr.E_NOTIMPL; }
    }

    [ComVisible(true)]
    [ClassInterface(ClassInterfaceType.None)]
    public sealed class CommandEnumerator : IEnumExplorerCommand
    {
        private readonly IExplorerCommand[] commands;
        private int position;

        internal CommandEnumerator(IExplorerCommand[] commands) { this.commands = commands; }

        public int Next(uint count, IExplorerCommand[] result, IntPtr fetchedPtr)
        {
            int fetched = 0;
            while (fetched < count && position < commands.Length)
            {
                result[fetched++] = commands[position++];
            }
            if (fetchedPtr != IntPtr.Zero) Marshal.WriteInt32(fetchedPtr, fetched);
            return fetched == count ? Hr.S_OK : Hr.S_FALSE;
        }

        public int Skip(uint count)
        {
            position = (int)Math.Min((long)commands.Length, position + (long)count);
            return position < commands.Length ? Hr.S_OK : Hr.S_FALSE;
        }

        public int Reset() { position = 0; return Hr.S_OK; }

        public int Clone(out IEnumExplorerCommand clone)
        {
            CommandEnumerator copy = new CommandEnumerator(commands);
            copy.position = position;
            clone = copy;
            return Hr.S_OK;
        }
    }

    internal static class ShellItems
    {
        private const uint SIGDN_FILESYSPATH = 0x80058000;

        /// File-system paths of the selection (items without one are skipped).
        public static List<string> Paths(IShellItemArray items, int max)
        {
            List<string> paths = new List<string>();
            if (items == null) return paths;
            try
            {
                uint count;
                if (items.GetCount(out count) != 0) return paths;
                for (uint i = 0; i < count && paths.Count < max; i++)
                {
                    IShellItem item;
                    if (items.GetItemAt(i, out item) != 0 || item == null) continue;
                    IntPtr p;
                    if (item.GetDisplayName(SIGDN_FILESYSPATH, out p) == 0 && p != IntPtr.Zero)
                    {
                        paths.Add(Marshal.PtrToStringUni(p));
                        Marshal.FreeCoTaskMem(p);
                    }
                    Marshal.ReleaseComObject(item);
                }
            }
            catch (Exception) { }
            return paths;
        }
    }

    // ----- COM interface definitions (shobjidl_core.h) -----

    [ComImport, Guid("a08ce4d0-fa25-44ab-b57c-c7b1c323e0b9"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IExplorerCommand
    {
        [PreserveSig] int GetTitle(IShellItemArray items, [MarshalAs(UnmanagedType.LPWStr)] out string name);
        [PreserveSig] int GetIcon(IShellItemArray items, [MarshalAs(UnmanagedType.LPWStr)] out string icon);
        [PreserveSig] int GetToolTip(IShellItemArray items, [MarshalAs(UnmanagedType.LPWStr)] out string infoTip);
        [PreserveSig] int GetCanonicalName(out Guid guid);
        [PreserveSig] int GetState(IShellItemArray items, [MarshalAs(UnmanagedType.Bool)] bool okToBeSlow, out uint state);
        [PreserveSig] int Invoke(IShellItemArray items, IntPtr bindCtx);
        [PreserveSig] int GetFlags(out uint flags);
        [PreserveSig] int EnumSubCommands(out IEnumExplorerCommand commands);
    }

    [ComImport, Guid("a88826f8-186f-4987-aade-ea0cef8fbfe8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IEnumExplorerCommand
    {
        [PreserveSig] int Next(uint count,
            [Out, MarshalAs(UnmanagedType.LPArray, ArraySubType = UnmanagedType.Interface, SizeParamIndex = 0)] IExplorerCommand[] commands,
            IntPtr fetched);
        [PreserveSig] int Skip(uint count);
        [PreserveSig] int Reset();
        [PreserveSig] int Clone(out IEnumExplorerCommand clone);
    }

    [ComImport, Guid("b63ea76d-1f85-456f-a19c-48159efa858b"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IShellItemArray
    {
        [PreserveSig] int BindToHandler(IntPtr bindCtx, ref Guid handler, ref Guid iid, out IntPtr result);
        [PreserveSig] int GetPropertyStore(int flags, ref Guid iid, out IntPtr result);
        [PreserveSig] int GetPropertyDescriptionList(IntPtr keyType, ref Guid iid, out IntPtr result);
        [PreserveSig] int GetAttributes(int flags, uint mask, out uint attributes);
        [PreserveSig] int GetCount(out uint count);
        [PreserveSig] int GetItemAt(uint index, out IShellItem item);
        [PreserveSig] int EnumItems(out IntPtr enumerator);
    }

    [ComImport, Guid("43826d1e-e718-42ee-bc55-a1e261c37bfe"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IShellItem
    {
        [PreserveSig] int BindToHandler(IntPtr bindCtx, ref Guid handler, ref Guid iid, out IntPtr result);
        [PreserveSig] int GetParent(out IShellItem parent);
        [PreserveSig] int GetDisplayName(uint sigdn, out IntPtr name);
        [PreserveSig] int GetAttributes(uint mask, out uint attributes);
        [PreserveSig] int Compare(IShellItem other, uint hint, out int order);
    }
}
