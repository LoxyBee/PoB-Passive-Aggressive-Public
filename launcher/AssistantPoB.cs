using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;

internal static class AssistantPoB
{
    private const string Title = "PoB: Passive Aggressive";
    private static readonly JavaScriptSerializer Json = new JavaScriptSerializer();
    private sealed class Connection
    {
        public string session { get; set; }
        public string directory { get; set; }
        public int pid { get; set; }
    }

    [STAThread]
    private static int Main(string[] args)
    {
        bool check = Array.IndexOf(args, "--check") >= 0;
        try
        {
            bool owner;
            using (var gate = new Mutex(true, @"Local\PoB-Assistant-Startup-" +
                Application.StartupPath.ToUpperInvariant().GetHashCode(), out owner))
            {
                if (!owner) return 2;
                try { return Launch(Application.StartupPath, check); }
                finally { gate.ReleaseMutex(); }
            }
        }
        catch (Exception e)
        {
            try { File.WriteAllText(Path.Combine(Application.StartupPath, ".assistant-bridge", "launcher-error.log"), e.ToString()); }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
            if (!check) MessageBox.Show(e.Message, Title, MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool MoveFileEx(string existing, string target, int flags);

    private static void WriteJson(string path, object value)
    {
        string temp = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        try
        {
            File.WriteAllText(temp, Json.Serialize(value), new UTF8Encoding(false));
            // Rename in place without requiring permission to copy the old file's ACL.
            if (!MoveFileEx(temp, path, 1))
                throw new IOException("Could not update " + path + "\n" +
                    new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error()).Message);
        }
        finally { if (File.Exists(temp)) File.Delete(temp); }
    }

    private static bool AlreadyRunning(string path, string exe)
    {
        // A stale PID can belong to an unrelated, protected process.
        foreach (var process in Process.GetProcessesByName(Path.GetFileNameWithoutExtension(exe)))
        {
            using (process)
            {
                try
                {
                    if (!process.HasExited && String.Equals(process.MainModule.FileName, exe,
                        StringComparison.OrdinalIgnoreCase)) return true;
                }
                catch (InvalidOperationException) { }
                catch (System.ComponentModel.Win32Exception)
                {
                    if (File.Exists(path) && Json.Deserialize<Connection>(File.ReadAllText(path)).pid == process.Id)
                        return true;
                }
            }
        }
        return false;
    }

    private sealed class Splash : Form
    {
        public Splash()
        {
            Text = Title;
            FormBorderStyle = FormBorderStyle.None;
            ShowInTaskbar = false;
            StartPosition = FormStartPosition.CenterScreen;
            ClientSize = new Size(502, 160);
            BackColor = Color.FromArgb(19, 19, 23);
            DoubleBuffered = true;
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            using (var trim = new Pen(Color.FromArgb(157, 124, 70)))
            using (var gold = new SolidBrush(Color.FromArgb(228, 191, 128)))
            using (var title = new Font("Georgia", 27, FontStyle.Bold, GraphicsUnit.Pixel))
            using (var note = new Font("Georgia", 17, FontStyle.Italic, GraphicsUnit.Pixel))
            using (var small = new Font("Segoe UI", 13, GraphicsUnit.Pixel))
            using (var center = new StringFormat { Alignment = StringAlignment.Center })
            {
                var g = e.Graphics;
                g.DrawRectangle(trim, 5, 5, ClientSize.Width-11, ClientSize.Height-11);
                g.DrawString(Title, title, gold, 251, 26, center);
                g.DrawString("That's an interesting allocation.", note, Brushes.Gainsboro, 251, 73, center);
                g.DrawString("PATH OF BUILDING   /   POE2    +    RC3", small, Brushes.DarkGray, 251, 116, center);
            }
        }
    }

    private static int Launch(string root, bool check)
    {
        string runtime = Path.Combine(root, "runtime");
        string exe = Path.Combine(runtime, "Path{space}of{space}Building-PoE2.exe");
        string src = Path.Combine(root, "src");
        if (!File.Exists(exe) || !File.Exists(Path.Combine(src, "Launch.lua")))
            throw new FileNotFoundException("Keep PoB - Passive Aggressive.exe beside the runtime and src folders. Create a shortcut to move it to your desktop.");
        string bridge = Path.Combine(root, ".assistant-bridge");
        string state = Path.Combine(bridge, "connection.json");
        if (AlreadyRunning(state, exe))
        {
            if (!check) MessageBox.Show("The custom PoB client is already running. Select it on your taskbar.", Title);
            return 2;
        }
        string session = Guid.NewGuid().ToString("N");
        string directory = Path.Combine(bridge, session);
        Directory.CreateDirectory(directory);
        WriteJson(Path.Combine(src, "assistant-connection.json"), new { session, directory });
        using (var splash = check ? null : new Splash())
        using (var client = Process.Start(new ProcessStartInfo(exe) {
            WorkingDirectory = runtime, UseShellExecute = false, CreateNoWindow = true,
            WindowStyle = check ? ProcessWindowStyle.Hidden : ProcessWindowStyle.Normal
        }))
        {
            if (splash != null) { splash.Show(); splash.Refresh(); }
            WriteJson(state, new Connection { session = session, directory = directory, pid = client.Id });
            var timer = Stopwatch.StartNew();
            while (!File.Exists(Path.Combine(directory, "heartbeat.json")))
            {
                if (splash != null) Application.DoEvents();
                if (client.WaitForExit(100))
                    throw new Exception("PoB closed during startup. Check startup.log and error.log in\n" + directory);
                if (timer.Elapsed.TotalSeconds > 50)
                    throw new Exception("PoB started but the assistant connection has not responded. Check startup.log in\n" + directory);
            }
            return 0;
        }
    }
}
