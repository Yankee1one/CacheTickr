using System;
using System.Security.Principal;
using System.Threading.Tasks;
using System.ComponentModel;
using System.Diagnostics;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Windows.Forms;

internal static class Program
{
    [STAThread]
    private static int Main(string[] args)
    {
        if (args.Length == 1 && args[0] == "--check")
        {
            {
                var monitor = new MemoryMonitor();
                var sample = monitor.Read();
                using (var tray = new Tray(monitor, true)) { }
                return sample.TotalPhysical > 0 && sample.AvailablePhysical <= sample.TotalPhysical
                    && MemoryMonitor.NativeLayoutIsValid() ? 0 : 1;
            }
        }

        using (var identity = WindowsIdentity.GetCurrent())
        {
            if (!new WindowsPrincipal(identity).IsInRole(WindowsBuiltInRole.Administrator))
            {
                try
                {
                    Process.Start(new ProcessStartInfo(Application.ExecutablePath) { Verb = "runas", UseShellExecute = true });
                    return 0;
                }
                catch (Win32Exception error)
                {
                    MessageBox.Show("Sistem geneli temizlik için yönetici izni gerekli. (" + error.NativeErrorCode + ")",
                        "CacheTickr", MessageBoxButtons.OK, MessageBoxIcon.Information);
                    return 1;
                }
            }
        }

        using (var instance = new System.Threading.Mutex(false, @"Local\CacheTickr"))
        {
            if (!instance.WaitOne(0)) return 0;
            Application.EnableVisualStyles();
            try
            {
                var monitor = new MemoryMonitor();
                using (var tray = new Tray(monitor))
                    Application.Run(tray);
                return 0;
            }
            catch (Win32Exception error)
            {
                MessageBox.Show(error.Message, "CacheTickr", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }
        }
    }
}

internal sealed class Tray : ApplicationContext
{
    private readonly NotifyIcon icon = new NotifyIcon();
    private readonly ContextMenuStrip menu = new ContextMenuStrip();
    private readonly Timer timer = new Timer();
    private readonly Timer cleanupTimer = new Timer();
    private readonly ToolStripItem status;
    private readonly ToolStripItem result;
    private readonly MemoryMonitor monitor;
    private bool paused;
    private bool cleaning;
    private readonly ToolStripItem clean;
    public Tray(MemoryMonitor monitor, bool startPaused = false)
    {
        this.monitor = monitor;
        paused = startPaused;
        status = menu.Items.Add("RAM ölçülüyor");
        status.Enabled = false;
        result = menu.Items.Add("Henüz otomatik müdahale yapılmadı");
        result.Enabled = false;
        clean = menu.Items.Add("Belleği temizle");
        clean.Enabled = !startPaused;
        clean.Click += async delegate { await RunCleanup(); };
        var toggle = menu.Items.Add(paused ? "İzlemeyi sürdür" : "Duraklat");
        toggle.Click += async delegate
        {
            paused = !paused;
            toggle.Text = paused ? "İzlemeyi sürdür" : "Duraklat";
            Tick();
            cleanupTimer.Enabled = !paused;
            if (!paused) await RunCleanup();
        };
        menu.Items.Add("Çıkış").Click += delegate { ExitThread(); };
        icon.Icon = SystemIcons.Information;
        icon.ContextMenuStrip = menu;
        icon.Visible = true;
        timer.Interval = 5000;
        timer.Tick += delegate { Tick(); };
        Tick();
        timer.Start();
        cleanupTimer.Interval = 30000;
        cleanupTimer.Tick += async delegate { await RunCleanup(); };
        if (!paused)
        {
            cleanupTimer.Start();
            EventHandler startup = null;
            startup = async delegate
            {
                Application.Idle -= startup;
                await RunCleanup();
            };
            Application.Idle += startup;
        }
    }

    private void Tick()
    {
        try
        {
            var sample = monitor.Read();
            status.Text = String.Format("RAM %{0}  •  {1:N0} MB kullanılabilir",
                sample.Load, sample.AvailablePhysical / 1048576.0);
            icon.Text = "CacheTickr | %" + sample.Load + (paused ? " | Duraklatıldı" : "");

        }
        catch (Win32Exception error)
        {
            status.Text = "Ölçüm hatası (" + error.NativeErrorCode + ")";
            icon.Text = "CacheTickr | Ölçüm hatası";
        }
    }

    private async Task RunCleanup()
    {
        if (cleaning) return;
        cleaning = true;
        clean.Enabled = false;
        try
        {
            result.Text = "Bellek temizleniyor";
            var summary = await Task.Run(() => monitor.CleanSystem());
            result.Text = DateTime.Now.ToString("HH:mm:ss") + "  •  " + summary;
            Tick();
        }
        catch (Win32Exception error)
        {
            result.Text = "Temizlik hatası (" + error.NativeErrorCode + ")";
        }
        finally
        {
            cleaning = false;
            clean.Enabled = true;
        }
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            cleanupTimer.Dispose();
            timer.Dispose();
            icon.Visible = false;
            icon.Dispose();
            menu.Dispose();
        }
        base.Dispose(disposing);
    }
}

internal sealed class MemoryMonitor
{

    public MemoryStatus Read()
    {
        var value = new MemoryStatus();
        value.Size = (uint)Marshal.SizeOf(typeof(MemoryStatus));
        if (!GlobalMemoryStatusEx(ref value)) throw new Win32Exception();
        return value;
    }

    public string CleanSystem()
    {
        var before = Read();
        bool previous;
        int quota = RtlAdjustPrivilege(5, true, false, out previous);
        int profile = RtlAdjustPrivilege(13, true, false, out previous);

        var cache = new FileCacheInformation();
        cache.MinimumWorkingSet = new UIntPtr(UIntPtr.Size == 8 ? ulong.MaxValue : uint.MaxValue);
        cache.MaximumWorkingSet = cache.MinimumWorkingSet;
        int cacheStatus = quota < 0 ? quota : SetFileCache(81, ref cache, Marshal.SizeOf(typeof(FileCacheInformation)));
        int workingStatus = profile < 0 ? profile : SetMemoryList(80, 2, 4);
        int standbyStatus = profile < 0 ? profile : SetMemoryList(80, 4, 4);

        var after = Read();
        double change = ((double)after.AvailablePhysical - before.AvailablePhysical) / 1048576;
        string measured = String.Format("Kullanılabilir RAM {0:+0;-0;0} MB", change);
        if (cacheStatus >= 0 && workingStatus >= 0 && standbyStatus >= 0) return measured;
        return String.Format("{0} | Önbellek {1:X8}, çalışma kümesi {2:X8}, standby {3:X8}",
            measured, cacheStatus, workingStatus, standbyStatus);
    }

    public static bool NativeLayoutIsValid()
    {
        return Marshal.SizeOf(typeof(FileCacheInformation)) == (IntPtr.Size == 8 ? 64 : 36);
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct FileCacheInformation
    {
        public UIntPtr CurrentSize, PeakSize;
        public uint PageFaultCount;
        public UIntPtr MinimumWorkingSet, MaximumWorkingSet, CurrentSizeIncludingTransition,
            PeakSizeIncludingTransition;
        public uint TransitionRePurposeCount, Flags;
    }
    [StructLayout(LayoutKind.Sequential)]
    internal struct MemoryStatus
    {
        public uint Size, Load;
        public ulong TotalPhysical, AvailablePhysical, TotalPageFile, AvailablePageFile,
            TotalVirtual, AvailableVirtual, AvailableExtendedVirtual;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GlobalMemoryStatusEx(ref MemoryStatus status);
    [DllImport("ntdll.dll")]
    private static extern int RtlAdjustPrivilege(uint privilege,
        [MarshalAs(UnmanagedType.U1)] bool enable, [MarshalAs(UnmanagedType.U1)] bool currentThread,
        [MarshalAs(UnmanagedType.U1)] out bool previous);

    [DllImport("ntdll.dll", EntryPoint = "NtSetSystemInformation")]
    private static extern int SetFileCache(int informationClass, ref FileCacheInformation cache, int size);

    [DllImport("ntdll.dll", EntryPoint = "NtSetSystemInformation")]
    private static extern int SetMemoryList(int informationClass, ref int command, int size);

    private static int SetMemoryList(int informationClass, int command, int size)
    {
        return SetMemoryList(informationClass, ref command, size);
    }
}
