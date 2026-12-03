using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Windows.Forms;

// Tiny single-file launcher for SparkDrop on Windows.
//
// The build script embeds the Flutter release bundle as SparkDrop.Payload and
// its version as SparkDrop.Version. On first launch this program extracts the
// bundle to %LOCALAPPDATA%\SparkDrop\app and starts sparkdrop.exe. Afterwards it
// prefers the folder recorded by the onboarding screen in
// %APPDATA%\SparkDrop\install.txt. A newer launcher upgrades that folder in
// place before starting it.
internal static class Program
{
    private const string PayloadResource = "SparkDrop.Payload";
    private const string VersionResource = "SparkDrop.Version";
    private const string VersionFile = "version.txt";

    private static readonly string DefaultAppDir = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "SparkDrop", "app");

    private static readonly string MarkerPath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
        "SparkDrop", "install.txt");

    [STAThread]
    private static int Main()
    {
        string version = ReadEmbeddedVersion();
        string targetDir = ResolveTargetDirectory();
        string exe = Path.Combine(targetDir, "sparkdrop.exe");

        if (!IsCurrentVersion(targetDir, exe, version))
        {
            try
            {
                ExtractWithSplash(targetDir);
            }
            catch (Exception ex)
            {
                MessageBox.Show(
                    "SparkDrop could not be prepared. Close any running SparkDrop "
                        + "window and try again.\n\n" + ex.Message,
                    "SparkDrop",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error);
                return 1;
            }
        }
        if (!File.Exists(exe))
        {
            MessageBox.Show(
                "SparkDrop could not be prepared. Please download the file again.",
                "SparkDrop",
                MessageBoxButtons.OK,
                MessageBoxIcon.Error);
            return 1;
        }

        Launch(exe);
        return 0;
    }

    private static string ReadEmbeddedVersion()
    {
        try
        {
            using (Stream stream =
                       Assembly.GetExecutingAssembly().GetManifestResourceStream(
                           VersionResource))
            {
                if (stream == null)
                {
                    return string.Empty;
                }
                using (StreamReader reader = new StreamReader(stream))
                {
                    return reader.ReadToEnd().Trim();
                }
            }
        }
        catch (IOException)
        {
            return string.Empty;
        }
    }

    private static string ResolveTargetDirectory()
    {
        try
        {
            if (File.Exists(MarkerPath))
            {
                string dir = File.ReadAllText(MarkerPath).Trim();
                if (dir.Length > 0
                    && File.Exists(Path.Combine(dir, "sparkdrop.exe")))
                {
                    return dir;
                }
            }
        }
        catch (IOException)
        {
        }
        catch (UnauthorizedAccessException)
        {
        }
        return DefaultAppDir;
    }

    private static bool IsCurrentVersion(
        string targetDir,
        string executable,
        string version)
    {
        if (version.Length == 0 || !File.Exists(executable))
        {
            return false;
        }
        string marker = Path.Combine(targetDir, VersionFile);
        try
        {
            return File.Exists(marker)
                && File.ReadAllText(marker).Trim() == version;
        }
        catch (IOException)
        {
            return false;
        }
        catch (UnauthorizedAccessException)
        {
            return false;
        }
    }

    private static void ExtractWithSplash(string targetDir)
    {
        using (SplashForm splash = new SplashForm())
        {
            splash.Show();
            Application.DoEvents();
            string zipPath = Path.Combine(
                Path.GetTempPath(),
                "sparkdrop-" + Guid.NewGuid().ToString("N") + ".zip");
            try
            {
                using (Stream payload =
                           Assembly.GetExecutingAssembly().GetManifestResourceStream(
                               PayloadResource))
                {
                    if (payload == null)
                    {
                        throw new InvalidOperationException("SparkDrop payload is missing.");
                    }
                    using (FileStream file = File.Create(zipPath))
                    {
                        payload.CopyTo(file);
                    }
                }
                ExtractPayload(zipPath, targetDir);
            }
            finally
            {
                try
                {
                    if (File.Exists(zipPath))
                    {
                        File.Delete(zipPath);
                    }
                }
                catch (IOException)
                {
                }
                splash.Close();
            }
        }
    }

    private static void ExtractPayload(string zipPath, string targetDir)
    {
        string root = Path.GetFullPath(targetDir);
        if (!root.EndsWith(Path.DirectorySeparatorChar.ToString()))
        {
            root += Path.DirectorySeparatorChar;
        }
        Directory.CreateDirectory(root);
        using (ZipArchive archive = ZipFile.OpenRead(zipPath))
        {
            foreach (ZipArchiveEntry entry in archive.Entries)
            {
                string destination = Path.GetFullPath(
                    Path.Combine(targetDir, entry.FullName));
                if (!destination.StartsWith(
                        root,
                        StringComparison.OrdinalIgnoreCase))
                {
                    throw new InvalidOperationException(
                        "SparkDrop payload contains an invalid path.");
                }
                if (entry.Name.Length == 0)
                {
                    Directory.CreateDirectory(destination);
                    continue;
                }
                string parent = Path.GetDirectoryName(destination);
                if (!string.IsNullOrEmpty(parent))
                {
                    Directory.CreateDirectory(parent);
                }
                entry.ExtractToFile(destination, true);
            }
        }
    }

    private static void Launch(string executable)
    {
        ProcessStartInfo start = new ProcessStartInfo(executable);
        start.WorkingDirectory = Path.GetDirectoryName(executable);
        start.UseShellExecute = true;
        Process.Start(start);
    }
}

internal sealed class SplashForm : Form
{
    public SplashForm()
    {
        Text = "SparkDrop";
        FormBorderStyle = FormBorderStyle.None;
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(440, 190);
        BackColor = Color.FromArgb(252, 251, 250);

        Label title = new Label();
        title.Text = "SparkDrop";
        title.Font = new Font("Segoe UI", 22F, FontStyle.Bold);
        title.ForeColor = Color.FromArgb(26, 26, 25);
        title.AutoSize = true;
        title.Location = new Point(30, 30);
        Controls.Add(title);

        Label subtitle = new Label();
        subtitle.Text = "Đang chuẩn bị SparkDrop… / Preparing SparkDrop…";
        subtitle.Font = new Font("Segoe UI", 9.5F, FontStyle.Regular);
        subtitle.ForeColor = Color.FromArgb(98, 98, 92);
        subtitle.AutoSize = true;
        subtitle.Location = new Point(33, 82);
        Controls.Add(subtitle);

        ProgressBar progress = new ProgressBar();
        progress.Style = ProgressBarStyle.Marquee;
        progress.MarqueeAnimationSpeed = 28;
        progress.Location = new Point(33, 120);
        progress.Size = new Size(374, 6);
        Controls.Add(progress);
    }
}
