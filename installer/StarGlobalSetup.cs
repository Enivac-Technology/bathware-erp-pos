using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Win32;

namespace StarGlobalSetup
{
    static class Program
    {
        [STAThread]
        static void Main(string[] args)
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            bool silent = args.Length > 0 && args[0].Equals("/silent", StringComparison.OrdinalIgnoreCase);
            if (silent)
            {
                try
                {
                    InstallerEngine.Install(
                        InstallerEngine.DefaultInstallDir,
                        createDesktopShortcut: true,
                        onProgress: null
                    );
                }
                catch (Exception ex)
                {
                    MessageBox.Show("Install failed: " + ex.Message, "Star Global Ceramic ERP", MessageBoxButtons.OK, MessageBoxIcon.Error);
                }
                return;
            }
            Application.Run(new SetupForm());
        }
    }

    static class InstallerEngine
    {
        public static string DefaultInstallDir
        {
            get
            {
                return Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                    "StarGlobalCeramicERP"
                );
            }
        }

        private static void ReportProgress(Action<int, string> onProgress, int pct, string msg)
        {
            if (onProgress != null) onProgress(pct, msg);
        }

        public static void Install(string targetDir, bool createDesktopShortcut, Action<int, string> onProgress)
        {
            ReportProgress(onProgress, 10, "Checking running Star Global ERP instances...");
            foreach (var proc in Process.GetProcessesByName("bathware_shop_erp"))
            {
                try
                {
                    if (!proc.CloseMainWindow())
                    {
                        proc.Kill();
                    }
                    else if (!proc.WaitForExit(2500))
                    {
                        proc.Kill();
                    }
                    proc.WaitForExit(3000);
                }
                catch { }
            }
            Thread.Sleep(350);

            ReportProgress(onProgress, 25, "Preparing installation folder...");
            Directory.CreateDirectory(targetDir);

            // Clear old application binaries cleanly; shop database lives in %AppData% and stays untouched.
            foreach (string file in Directory.GetFiles(targetDir))
            {
                try { File.Delete(file); } catch { }
            }
            foreach (string dir in Directory.GetDirectories(targetDir))
            {
                try { Directory.Delete(dir, true); } catch { }
            }

            ReportProgress(onProgress, 45, "Installing application files...");
            var asm = Assembly.GetExecutingAssembly();
            using (Stream resStream = asm.GetManifestResourceStream("ReleasePayload.zip"))
            {
                if (resStream == null)
                    throw new InvalidOperationException("Embedded application payload is missing.");

                using (var archive = new ZipArchive(resStream, ZipArchiveMode.Read))
                {
                    int total = Math.Max(1, archive.Entries.Count);
                    int done = 0;
                    string fullTargetRoot = Path.GetFullPath(targetDir).TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar;
                    foreach (var entry in archive.Entries)
                    {
                        string destPath = Path.GetFullPath(Path.Combine(targetDir, entry.FullName));
                        if (!destPath.StartsWith(fullTargetRoot, StringComparison.OrdinalIgnoreCase))
                            continue;

                        if (string.IsNullOrEmpty(entry.Name))
                        {
                            Directory.CreateDirectory(destPath);
                        }
                        else
                        {
                            Directory.CreateDirectory(Path.GetDirectoryName(destPath));
                            entry.ExtractToFile(destPath, true);
                        }
                        done++;
                        int pct = 45 + (int)((done * 40.0) / total);
                        ReportProgress(onProgress, Math.Min(85, pct), "Extracting: " + entry.Name);
                    }
                }
            }

            string exePath = Path.Combine(targetDir, "bathware_shop_erp.exe");
            if (!File.Exists(exePath))
                throw new FileNotFoundException("bathware_shop_erp.exe was not found after installation.");

            ReportProgress(onProgress, 90, "Creating Start Menu and Desktop shortcuts...");
            string startMenuDir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.StartMenu),
                "Programs"
            );
            CreateShortcut(Path.Combine(startMenuDir, "Star Global Ceramic ERP.lnk"), exePath, targetDir);
            if (createDesktopShortcut)
            {
                string desktopDir = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
                CreateShortcut(Path.Combine(desktopDir, "Star Global Ceramic ERP.lnk"), exePath, targetDir);
            }

            ReportProgress(onProgress, 95, "Registering Windows uninstall entry...");
            try
            {
                using (var key = Registry.CurrentUser.CreateSubKey(@"Software\Microsoft\Windows\CurrentVersion\Uninstall\StarGlobalCeramicERP"))
                {
                    key.SetValue("DisplayName", "Star Global Ceramic ERP & POS");
                    key.SetValue("Publisher", "Star Global Ceramic");
                    key.SetValue("DisplayVersion", "2.0.0");
                    key.SetValue("DisplayIcon", exePath);
                    key.SetValue("InstallLocation", targetDir);
                    key.SetValue("NoModify", 1, RegistryValueKind.DWord);
                    key.SetValue("NoRepair", 1, RegistryValueKind.DWord);
                    key.SetValue(
                        "UninstallString",
                        string.Format(
                            "cmd.exe /c taskkill /IM bathware_shop_erp.exe /F >nul 2>&1 & timeout /t 1 /nobreak >nul & rmdir /s /q \"{0}\" & del /q \"%USERPROFILE%\\Desktop\\Star Global Ceramic ERP.lnk\" >nul 2>&1 & del /q \"%APPDATA%\\Microsoft\\Windows\\Start Menu\\Programs\\Star Global Ceramic ERP.lnk\" >nul 2>&1 & reg delete HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\StarGlobalCeramicERP /f",
                            targetDir
                        )
                    );
                }
            }
            catch { }

            ReportProgress(onProgress, 100, "Installation complete.");
        }

        private static void CreateShortcut(string shortcutPath, string targetExe, string workingDir)
        {
            try
            {
                Type shellType = Type.GetTypeFromProgID("WScript.Shell");
                dynamic shell = Activator.CreateInstance(shellType);
                dynamic shortcut = shell.CreateShortcut(shortcutPath);
                shortcut.TargetPath = targetExe;
                shortcut.WorkingDirectory = workingDir;
                shortcut.IconLocation = targetExe + ",0";
                shortcut.Description = "Star Global Ceramic ERP & POS";
                shortcut.Save();
            }
            catch { }
        }
    }

    public class SetupForm : Form
    {
        private readonly Label _titleLabel;
        private readonly Label _subLabel;
        private readonly Label _pathLabel;
        private readonly CheckBox _desktopChk;
        private readonly CheckBox _launchChk;
        private readonly ProgressBar _progress;
        private readonly Label _statusLabel;
        private readonly Button _installBtn;
        private readonly Button _cancelBtn;

        public SetupForm()
        {
            Text = "Star Global Ceramic ERP & POS — Setup";
            try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            MinimizeBox = true;
            StartPosition = FormStartPosition.CenterScreen;
            ClientSize = new Size(500, 310);
            BackColor = Color.White;
            Font = new Font("Segoe UI", 9.5f);

            var header = new Panel
            {
                Dock = DockStyle.Top,
                Height = 76,
                BackColor = Color.FromArgb(17, 17, 20),
                Padding = new Padding(20, 14, 20, 10)
            };
            _titleLabel = new Label
            {
                Text = "STAR GLOBAL CERAMIC",
                ForeColor = Color.White,
                Font = new Font("Segoe UI", 14f, FontStyle.Bold),
                AutoSize = true,
                Location = new Point(20, 14)
            };
            _subLabel = new Label
            {
                Text = "ERP & POS Windows Installer / Updater",
                ForeColor = Color.FromArgb(252, 165, 165),
                Font = new Font("Segoe UI", 9.5f, FontStyle.Bold),
                AutoSize = true,
                Location = new Point(21, 42)
            };
            var redBar = new Panel
            {
                Dock = DockStyle.Bottom,
                Height = 3,
                BackColor = Color.FromArgb(196, 22, 28)
            };
            header.Controls.Add(_titleLabel);
            header.Controls.Add(_subLabel);
            header.Controls.Add(redBar);
            Controls.Add(header);

            var bodyTitle = new Label
            {
                Text = "Ready to install or update Star Global Ceramic ERP on this PC.\nAll existing shop bills, stock, and user accounts remain safely preserved.",
                ForeColor = Color.FromArgb(51, 65, 85),
                Location = new Point(22, 92),
                Size = new Size(456, 38)
            };
            Controls.Add(bodyTitle);

            _pathLabel = new Label
            {
                Text = "Install Location:  " + InstallerEngine.DefaultInstallDir,
                ForeColor = Color.FromArgb(100, 116, 139),
                Font = new Font("Segoe UI", 8.5f),
                Location = new Point(22, 136),
                Size = new Size(456, 20)
            };
            Controls.Add(_pathLabel);

            _desktopChk = new CheckBox
            {
                Text = "Create Desktop Shortcut",
                Checked = true,
                Location = new Point(22, 164),
                AutoSize = true
            };
            _launchChk = new CheckBox
            {
                Text = "Launch Star Global Ceramic ERP after installation",
                Checked = true,
                Location = new Point(22, 188),
                AutoSize = true
            };
            Controls.Add(_desktopChk);
            Controls.Add(_launchChk);

            _progress = new ProgressBar
            {
                Location = new Point(22, 220),
                Size = new Size(456, 18),
                Minimum = 0,
                Maximum = 100
            };
            Controls.Add(_progress);

            _statusLabel = new Label
            {
                Text = "Click Install / Update to begin.",
                ForeColor = Color.FromArgb(71, 85, 105),
                Font = new Font("Segoe UI", 8.5f),
                Location = new Point(22, 244),
                Size = new Size(456, 18)
            };
            Controls.Add(_statusLabel);

            _installBtn = new Button
            {
                Text = "Install / Update",
                BackColor = Color.FromArgb(196, 22, 28),
                ForeColor = Color.White,
                FlatStyle = FlatStyle.Flat,
                Font = new Font("Segoe UI", 9.5f, FontStyle.Bold),
                Size = new Size(135, 34),
                Location = new Point(343, 266)
            };
            _installBtn.FlatAppearance.BorderSize = 0;
            _installBtn.Click += OnInstallClick;
            Controls.Add(_installBtn);

            _cancelBtn = new Button
            {
                Text = "Cancel",
                FlatStyle = FlatStyle.System,
                Size = new Size(88, 34),
                Location = new Point(245, 266)
            };
            _cancelBtn.Click += (s, e) => Close();
            Controls.Add(_cancelBtn);
        }

        private async void OnInstallClick(object sender, EventArgs e)
        {
            _installBtn.Enabled = false;
            _cancelBtn.Enabled = false;
            _desktopChk.Enabled = false;
            _launchChk.Enabled = false;

            string dir = InstallerEngine.DefaultInstallDir;
            bool desktop = _desktopChk.Checked;
            bool launch = _launchChk.Checked;

            try
            {
                await Task.Run(() => InstallerEngine.Install(dir, desktop, (pct, msg) =>
                {
                    if (!IsDisposed)
                    {
                        BeginInvoke((Action)(() =>
                        {
                            _progress.Value = Math.Max(0, Math.Min(100, pct));
                            _statusLabel.Text = msg;
                        }));
                    }
                }));

                if (launch)
                {
                    string exe = Path.Combine(dir, "bathware_shop_erp.exe");
                    if (File.Exists(exe))
                    {
                        Process.Start(new ProcessStartInfo
                        {
                            FileName = exe,
                            WorkingDirectory = dir,
                            UseShellExecute = true
                        });
                    }
                }
                else
                {
                    MessageBox.Show(
                        "Star Global Ceramic ERP & POS has been installed successfully!",
                        "Installation Complete",
                        MessageBoxButtons.OK,
                        MessageBoxIcon.Information
                    );
                }
                Close();
            }
            catch (Exception ex)
            {
                _installBtn.Enabled = true;
                _cancelBtn.Enabled = true;
                _desktopChk.Enabled = true;
                _launchChk.Enabled = true;
                _statusLabel.Text = "Installation failed.";
                MessageBox.Show("Installation error:\n\n" + ex.Message, "Setup Error", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
        }
    }
}
