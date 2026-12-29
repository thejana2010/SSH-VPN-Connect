using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Security;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using Microsoft.Win32;

namespace SSHVPNConnect
{
    public partial class MainWindow : Window
    {
        private static readonly string AppDataDir = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "SSHVPNConnect");
        private static readonly string ConfigFile = Path.Combine(AppDataDir, "config.ini");
        private static readonly string CredsDir = Path.Combine(AppDataDir, "creds");

        private const int INTERNET_OPTION_SETTINGS_CHANGED = 39;
        private const int INTERNET_OPTION_REFRESH = 37;

        [DllImport("wininet.dll", SetLastError = true)]
        private static extern bool InternetSetOption(IntPtr hInternet, int dwOption, IntPtr lpBuffer, int dwBufferLength);

        private Process _sshProcess;
        private TcpListener _tlsListener;
        private volatile string _lastTlsError;
        private CancellationTokenSource _tlsCts;
        private bool _isPasswordRevealed;
        private string _currentSocksPort = "1080";
        private string _currentAskpassFile;

        public MainWindow()
        {
            InitializeComponent();
            Directory.CreateDirectory(AppDataDir);
            Directory.CreateDirectory(CredsDir);

            Loaded += (_, __) =>
            {
                var sb = (Storyboard)FindResource("OrbAnimation");
                sb.Begin(this);
                LoadLastConfig();
                RefreshSavedButton();
                SetIndicatorState(IndicatorState.Disconnected);
            };
        }

        private enum IndicatorState { Disconnected, Connecting, Error }

        private void SetIndicatorState(IndicatorState state)
        {
            var pulseSb = (Storyboard)FindResource("RadarPulse");
            if (state == IndicatorState.Disconnected)
            {
                pulseSb.Stop(this);
                PulseRing.Opacity = 0;
                StatusDot.Fill = new SolidColorBrush(Color.FromRgb(142, 150, 164));
                FormStateBadge.Text = "Not connected";
                FormStateBadge.Foreground = new SolidColorBrush(Color.FromRgb(181, 196, 212));
                FormCard.BorderBrush = new SolidColorBrush(Color.FromArgb(72, 138, 234, 255));
            }
            else if (state == IndicatorState.Connecting)
            {
                PulseRing.Fill = new SolidColorBrush(Color.FromArgb(145, 255, 199, 51));
                StatusDot.Fill = new SolidColorBrush(Color.FromRgb(255, 199, 51));
                FormStateBadge.Text = "Connecting...";
                FormStateBadge.Foreground = new SolidColorBrush(Color.FromRgb(255, 214, 92));
                FormCard.BorderBrush = new SolidColorBrush(Color.FromArgb(130, 255, 199, 51));
                pulseSb.Begin(this, true);
            }
            else
            {
                pulseSb.Stop(this);
                PulseRing.Opacity = 0;
                StatusDot.Fill = new SolidColorBrush(Color.FromRgb(255, 76, 87));
                FormStateBadge.Text = "Connection failed";
                FormStateBadge.Foreground = new SolidColorBrush(Color.FromRgb(255, 122, 128));
                FormCard.BorderBrush = new SolidColorBrush(Color.FromArgb(130, 255, 76, 87));
            }
        }

        private void Header_MouseLeftButtonDown(object sender, MouseButtonEventArgs e)
        {
            if (e.ButtonState == MouseButtonState.Pressed)
                DragMove();
        }

        private void Minimize_Click(object sender, RoutedEventArgs e) => WindowState = WindowState.Minimized;

        private void Close_Click(object sender, RoutedEventArgs e) => Close();

        private void Window_Closing(object sender, System.ComponentModel.CancelEventArgs e)
        {
            if (IsTunnelRunning())
            {
                var res = MessageBox.Show(
                    "SSH VPN is still connected. Disconnect and exit?",
                    "SSH VPN Connect",
                    MessageBoxButton.YesNo,
                    MessageBoxImage.Question);
                if (res == MessageBoxResult.No)
                {
                    e.Cancel = true;
                    return;
                }
                StopTunnel();
            }
        }

        private void ToggleEye_Click(object sender, RoutedEventArgs e)
        {
            _isPasswordRevealed = !_isPasswordRevealed;
            if (_isPasswordRevealed)
            {
                PassPlainBox.Text = PassBox.Password;
                PassBox.Visibility = Visibility.Collapsed;
                PassPlainBox.Visibility = Visibility.Visible;
                EyeBtn.Foreground = new SolidColorBrush(Color.FromRgb(44, 247, 212));
            }
            else
            {
                PassBox.Password = PassPlainBox.Text;
                PassPlainBox.Visibility = Visibility.Collapsed;
                PassBox.Visibility = Visibility.Visible;
                EyeBtn.Foreground = new SolidColorBrush(Color.FromRgb(184, 235, 255));
            }
        }

        private string GetPasswordValue() => _isPasswordRevealed ? PassPlainBox.Text : PassBox.Password;

        private void SetPasswordValue(string value)
        {
            PassBox.Password = value;
            PassPlainBox.Text = value;
        }

        private string CurrentAccountKey()
        {
            var host = HostBox.Text.Trim();
            var port = string.IsNullOrWhiteSpace(PortBox.Text) ? "22" : PortBox.Text.Trim();
            var user = UserBox.Text.Trim();
            if (string.IsNullOrEmpty(host) || string.IsNullOrEmpty(user)) return null;
            return $"{user}@{host}:{port}";
        }

        private string CredPathFor(string account)
        {
            using (var sha = SHA256.Create())
            {
                var hash = BitConverter.ToString(sha.ComputeHash(Encoding.UTF8.GetBytes(account))).Replace("-", "");
                return Path.Combine(CredsDir, hash + ".bin");
            }
        }

        private void SavePasswordSecure(string account, string password)
        {
            var plain = Encoding.UTF8.GetBytes(password);
            var encrypted = ProtectedData.Protect(plain, null, DataProtectionScope.CurrentUser);
            File.WriteAllBytes(CredPathFor(account), encrypted);
        }

        private string LoadPasswordSecure(string account)
        {
            var path = CredPathFor(account);
            if (!File.Exists(path)) return null;
            var encrypted = File.ReadAllBytes(path);
            var plain = ProtectedData.Unprotect(encrypted, null, DataProtectionScope.CurrentUser);
            return Encoding.UTF8.GetString(plain);
        }

        private void DeletePasswordSecure(string account)
        {
            var path = CredPathFor(account);
            if (File.Exists(path)) File.Delete(path);
        }

        private void AccountField_Changed(object sender, System.Windows.Controls.TextChangedEventArgs e)
        {
            if (IsLoaded) RefreshSavedButton();
        }

        private void RefreshSavedButton()
        {
            var acct = CurrentAccountKey();
            if (acct != null && File.Exists(CredPathFor(acct)))
            {
                UnlockSavedBtn.Visibility = Visibility.Visible;
                SavePassToggle.IsChecked = true;
            }
            else
            {
                UnlockSavedBtn.Visibility = Visibility.Collapsed;
            }
        }

        private void UnlockSaved_Click(object sender, RoutedEventArgs e)
        {
            var acct = CurrentAccountKey();
            if (acct == null)
            {
                ShowFormError("Enter Server Host and Username first.");
                return;
            }
            try
            {
                var pw = LoadPasswordSecure(acct);
                if (pw != null)
                {
                    SetPasswordValue(pw);
                    FormErrorText.Visibility = Visibility.Collapsed;
                    SetIndicatorState(IndicatorState.Disconnected);
                }
                else
                {
                    ShowFormError("No saved password found for " + acct);
                }
            }
            catch (Exception ex)
            {
                ShowFormError("Could not decrypt saved password: " + ex.Message);
            }
        }

        private async void Connect_Click(object sender, RoutedEventArgs e)
        {
            var host = HostBox.Text.Trim();
            var portStr = string.IsNullOrWhiteSpace(PortBox.Text) ? "22" : PortBox.Text.Trim();
            var user = UserBox.Text.Trim();
            var pass = GetPasswordValue();
            var socks = string.IsNullOrWhiteSpace(SocksBox.Text) ? "1080" : SocksBox.Text.Trim();
            var sni = SniBox.Text.Trim();
            var savePass = SavePassToggle.IsChecked == true;

            if (string.IsNullOrEmpty(host)) { ShowFormError("Server IP or Hostname cannot be empty."); return; }
            if (string.IsNullOrEmpty(user)) { ShowFormError("Username cannot be empty."); return; }
            int port;
            if (!int.TryParse(portStr, out port) || port < 1 || port > 65535) { ShowFormError("Enter a valid SSH / TLS port."); return; }
            int socksPort;
            if (!int.TryParse(socks, out socksPort) || socksPort < 1 || socksPort > 65535) { ShowFormError("Enter a valid SOCKS5 port."); return; }
            if (!string.IsNullOrEmpty(sni) && !Regex.IsMatch(sni, "^[A-Za-z0-9.-]+$"))
            {
                ShowFormError("SNI can only contain letters, numbers, dots (.), and hyphens (-).");
                return;
            }

            var account = $"{user}@{host}:{port}";
            SaveLastConfig(host, portStr, user, socks, sni);

            FormErrorText.Visibility = Visibility.Collapsed;
            SetFormEnabled(false);
            ConnectBtn.Content = "Connecting...";
            SetIndicatorState(IndicatorState.Connecting);

            try
            {
                await Task.Run(() => StartTunnel(host, port, user, pass, socksPort, sni));

                if (savePass && !string.IsNullOrEmpty(pass))
                    SavePasswordSecure(account, pass);
                else if (!savePass)
                    DeletePasswordSecure(account);

                SetSystemSocksProxy(true, socksPort);
                _currentSocksPort = socks;

                SetPasswordValue("");
                StatusServerText.Text = account;
                StatusSniText.Text = string.IsNullOrEmpty(sni) ? "None (Direct SSH)" : sni;
                StatusProxyText.Text = $"SOCKS 127.0.0.1:{socks}";
                StatusIpText.Text = "Checking...";

                FormView.Visibility = Visibility.Collapsed;
                StatusView.Visibility = Visibility.Visible;
                Height = 335;
                ((Storyboard)FindResource("StatusRadarPulse")).Begin(this, true);

                var ip = await Task.Run(() => CheckPublicIpViaSocks(socksPort));
                StatusIpText.Text = ip;
            }
            catch (Exception ex)
            {
                StopTunnel();
                ShowFormError(ex.Message);
            }
            finally
            {
                ConnectBtn.Content = "Connect";
                SetFormEnabled(true);
            }
        }

        private async void CheckIp_Click(object sender, RoutedEventArgs e)
        {
            CheckIpBtn.IsEnabled = false;
            StatusIpText.Text = "Checking...";
            int port = int.TryParse(_currentSocksPort, out var p) ? p : 1080;
            StatusIpText.Text = await Task.Run(() => CheckPublicIpViaSocks(port));
            CheckIpBtn.IsEnabled = true;
        }

        private void Disconnect_Click(object sender, RoutedEventArgs e)
        {
            StopTunnel();
            ((Storyboard)FindResource("StatusRadarPulse")).Stop(this);
            StatusView.Visibility = Visibility.Collapsed;
            FormView.Visibility = Visibility.Visible;
            Height = 530;
            SetIndicatorState(IndicatorState.Disconnected);
            RefreshSavedButton();
        }

        private void StartTunnel(string host, int port, string user, string pass, int socksPort, string sni)
        {
            if (port < 1 || port > 65535)
                throw new Exception("SSH / TLS Port must be between 1 and 65535.");
            if (socksPort < 1 || socksPort > 65535)
                throw new Exception("Local SOCKS5 Port must be between 1 and 65535.");

            StopTunnel();
            if (IsLocalPortOpen(socksPort))
                throw new Exception($"Local SOCKS5 port {socksPort} is already in use by another app. Try another port (e.g. 1081).");

            bool isCommonTLSPort = (port == 443 || port == 444 || port == 8443);
            bool useTls = !string.IsNullOrEmpty(sni);

            try
            {
                StartTunnelAttempt(host, port, user, pass, socksPort, sni, useTls);
            }
            catch (Exception ex)
            {
                // Auto-fallback from plain SSH to TLS (no SNI) on standard TLS ports (443, 444, 8443)
                string lower = (ex.Message ?? "").ToLowerInvariant();
                bool plainNeedsTls = !useTls && isCommonTLSPort && (
                    lower.Contains("kex_exchange_identification") ||
                    lower.Contains("connection closed") ||
                    lower.Contains("banner exchange"));
                if (plainNeedsTls)
                {
                    StopTunnel();
                    StartTunnelAttempt(host, port, user, pass, socksPort, "", true);
                    return;
                }
                throw;
            }
        }

        private void StartTunnelAttempt(string host, int port, string user, string pass, int socksPort, string sni, bool useTls)
        {
            _lastTlsError = null;
            string targetHost = host;
            int targetPort = port;

            // Built-in TLS SNI forwarder using .NET SslStream (works Windows 7 -> 11, no openssl.exe needed!)
            if (useTls)
            {
                int localTlsPort = StartTlsForwarder(host, port, sni);
                targetHost = "127.0.0.1";
                targetPort = localTlsPort;
            }

            string sshPath, args;
            var sysSsh = FindExecutable(new[]
            {
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), "OpenSSH", "ssh.exe"),
                FindOnPath("ssh.exe")
            });
            var plinkPath = FindExecutable(new[]
            {
                Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "plink.exe"),
                FindOnPath("plink.exe")
            });

            var psi = new ProcessStartInfo
            {
                CreateNoWindow = true,
                UseShellExecute = false,
                RedirectStandardError = true,
                RedirectStandardOutput = true,
                RedirectStandardInput = true
            };

            if (sysSsh != null)
            {
                sshPath = sysSsh;
                var extraAuth = "";
                if (!string.IsNullOrEmpty(pass))
                {
                    _currentAskpassFile = Path.Combine(Path.GetTempPath(), $"sshvpn_askpass_{Guid.NewGuid():N}.cmd");
                    File.WriteAllText(_currentAskpassFile, "@echo off\r\necho %SSH_VPN_PASS%\r\n");
                    psi.EnvironmentVariables["SSH_VPN_PASS"] = pass;
                    psi.EnvironmentVariables["DISPLAY"] = "0";
                    psi.EnvironmentVariables["SSH_ASKPASS"] = _currentAskpassFile;
                    psi.EnvironmentVariables["SSH_ASKPASS_REQUIRE"] = "force";
                    extraAuth = "-o NumberOfPasswordPrompts=1";
                }
                else
                {
                    extraAuth = "-o BatchMode=yes";
                }
                args = $"-D 127.0.0.1:{socksPort} -C -N -o StrictHostKeyChecking=accept-new -o ConnectTimeout=15 -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -o ServerAliveCountMax=3 {extraAuth} -p {targetPort} {user}@{targetHost}";
            }
            else if (plinkPath != null)
            {
                sshPath = plinkPath;
                var pwArg = string.IsNullOrEmpty(pass) ? "-batch" : $"-pw \"{pass.Replace("\"", "\\\"")}\"";
                args = $"-ssh -N -C -D 127.0.0.1:{socksPort} -P {targetPort} {pwArg} {user}@{targetHost}";
            }
            else
            {
                throw new Exception("No SSH client found. On Windows 7/8, place plink.exe next to SSHVPNConnect.exe (or install OpenSSH).");
            }

            psi.FileName = sshPath;
            psi.Arguments = args;

            _sshProcess = Process.Start(psi);
            if (_sshProcess == null)
                throw new Exception("Failed to launch SSH client.");

            int maxTicks = useTls ? 50 : 34;
            for (int i = 0; i < maxTicks; i++)
            {
                if (_sshProcess.HasExited)
                {
                    var err = _sshProcess.StandardError.ReadToEnd().Replace("\r", " ").Replace("\n", " ").Trim();
                    var detail = !string.IsNullOrEmpty(_lastTlsError) ? _lastTlsError : err;
                    throw new Exception(FriendlyConnectionError(detail, port, sni));
                }
                if (IsLocalPortOpen(socksPort)) return;
                Thread.Sleep(500);
            }

            if (!string.IsNullOrEmpty(_lastTlsError))
                throw new Exception(FriendlyConnectionError(_lastTlsError, port, sni));
            if (useTls)
                throw new Exception($"Timed out waiting for local SOCKS5 port {socksPort}. The TLS handshake with {host}:{port}{(string.IsNullOrEmpty(sni) ? "" : $" (SNI: {sni})")} did not finish.");
            throw new Exception($"Timed out waiting for local SOCKS5 port {socksPort}. Check that {host}:{port} is reachable.");
        }

        private static string FriendlyConnectionError(string raw, int port, string sni)
        {
            string lower = (raw ?? "").ToLowerInvariant();
            if (!string.IsNullOrEmpty(sni) && (lower.Contains("wrong version number") || lower.Contains("unexpected eof") || lower.Contains("frame size")))
                return $"Port {port} did not respond with TLS/SSL for SNI ({sni}). Use your TLS/stunnel port (e.g. 443), or clear SNI for plain SSH.";
            if (lower.Contains("connection refused"))
                return $"Connection refused on port {port}. Verify the server is running and accepts connections on this port.";
            if (lower.Contains("permission denied") || lower.Contains("authentication"))
                return "Authentication failed. Double-check your username, password, or SSH key.";
            if (string.IsNullOrEmpty(raw))
                return "Connection failed or authentication rejected.";
            return raw.Length > 240 ? raw.Substring(0, 240) : raw;
        }

        private int StartTlsForwarder(string remoteHost, int remotePort, string sni)
        {
            _tlsCts = new CancellationTokenSource();
            var token = _tlsCts.Token;
            _tlsListener = new TcpListener(IPAddress.Loopback, 0);
            _tlsListener.Start();
            int localPort = ((IPEndPoint)_tlsListener.LocalEndpoint).Port;

            Task.Run(async () =>
            {
                while (!token.IsCancellationRequested)
                {
                    try
                    {
                        var client = await _tlsListener.AcceptTcpClientAsync();
                        var _ = Task.Run(async () =>
                        {
                            try
                            {
                                using (client)
                                using (var upstream = new TcpClient())
                                {
                                    await upstream.ConnectAsync(remoteHost, remotePort);
                                    using (var ssl = new SslStream(upstream.GetStream(), false, (s, c, ch, err) => true))
                                    {
                                        string targetSni = string.IsNullOrEmpty(sni) ? remoteHost : sni;
                                        await ssl.AuthenticateAsClientAsync(targetSni);
                                        var cStream = client.GetStream();
                                        var t1 = cStream.CopyToAsync(ssl, 81920, token);
                                        var t2 = ssl.CopyToAsync(cStream, 81920, token);
                                        await Task.WhenAny(t1, t2);
                                    }
                                }
                            }
                            catch (Exception ex)
                            {
                                _lastTlsError = ex.InnerException != null ? ex.InnerException.Message : ex.Message;
                            }
                        }, token);
                    }
                    catch { break; }
                }
            }, token);

            return localPort;
        }

        private bool IsTunnelRunning() => _sshProcess != null && !_sshProcess.HasExited;

        private void StopTunnel()
        {
            try
            {
                if (_sshProcess != null && !_sshProcess.HasExited)
                {
                    _sshProcess.Kill();
                    _sshProcess.WaitForExit(1500);
                }
            }
            catch { }
            _sshProcess = null;

            try { _tlsCts?.Cancel(); } catch { }
            try { _tlsListener?.Stop(); } catch { }
            _tlsListener = null;

            if (!string.IsNullOrEmpty(_currentAskpassFile) && File.Exists(_currentAskpassFile))
            {
                try { File.Delete(_currentAskpassFile); } catch { }
                _currentAskpassFile = null;
            }

            SetSystemSocksProxy(false, 0);
        }

        private static void SetSystemSocksProxy(bool enable, int socksPort)
        {
            using (var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Internet Settings", true))
            {
                if (key == null) return;
                if (enable)
                {
                    key.SetValue("ProxyEnable", 1, RegistryValueKind.DWord);
                    key.SetValue("ProxyServer", $"socks=127.0.0.1:{socksPort}", RegistryValueKind.String);
                }
                else
                {
                    key.SetValue("ProxyEnable", 0, RegistryValueKind.DWord);
                }
            }
            InternetSetOption(IntPtr.Zero, INTERNET_OPTION_SETTINGS_CHANGED, IntPtr.Zero, 0);
            InternetSetOption(IntPtr.Zero, INTERNET_OPTION_REFRESH, IntPtr.Zero, 0);
        }

        private static bool IsLocalPortOpen(int port)
        {
            try
            {
                using (var c = new TcpClient())
                {
                    var r = c.BeginConnect(IPAddress.Loopback, port, null, null);
                    bool ok = r.AsyncWaitHandle.WaitOne(250);
                    if (ok) c.EndConnect(r);
                    return ok;
                }
            }
            catch { return false; }
        }

        // Pure C# SOCKS5 client -> works on Windows 7 to 11 with zero curl.exe dependency
        private static string CheckPublicIpViaSocks(int socksPort)
        {
            try
            {
                using (var client = new TcpClient())
                {
                    client.ReceiveTimeout = 6000;
                    client.SendTimeout = 6000;
                    client.Connect(IPAddress.Loopback, socksPort);
                    var stream = client.GetStream();

                    // SOCKS5 greeting (no auth)
                    stream.Write(new byte[] { 0x05, 0x01, 0x00 }, 0, 3);
                    var resp = new byte[2];
                    if (stream.Read(resp, 0, 2) < 2 || resp[0] != 0x05 || resp[1] != 0x00) return "Unknown";

                    // CONNECT api.ipify.org:80
                    var hostBytes = Encoding.ASCII.GetBytes("api.ipify.org");
                    var req = new List<byte> { 0x05, 0x01, 0x00, 0x03, (byte)hostBytes.Length };
                    req.AddRange(hostBytes);
                    req.Add(0x00); req.Add(80);
                    stream.Write(req.ToArray(), 0, req.Count);

                    var reply = new byte[10];
                    if (stream.Read(reply, 0, 10) < 4 || reply[1] != 0x00) return "Unknown";

                    var http = Encoding.ASCII.GetBytes("GET / HTTP/1.1\r\nHost: api.ipify.org\r\nConnection: close\r\n\r\n");
                    stream.Write(http, 0, http.Length);

                    using (var sr = new StreamReader(stream, Encoding.ASCII))
                    {
                        var full = sr.ReadToEnd();
                        var idx = full.IndexOf("\r\n\r\n", StringComparison.Ordinal);
                        var body = idx >= 0 ? full.Substring(idx + 4).Trim() : full.Trim();
                        return string.IsNullOrEmpty(body) ? "Unknown" : body;
                    }
                }
            }
            catch { return "Unknown"; }
        }

        private static string FindExecutable(IEnumerable<string> candidates)
        {
            foreach (var c in candidates)
                if (!string.IsNullOrEmpty(c) && File.Exists(c)) return c;
            return null;
        }

        private static string FindOnPath(string exe)
        {
            var pathVar = Environment.GetEnvironmentVariable("PATH") ?? "";
            foreach (var dir in pathVar.Split(';'))
            {
                try
                {
                    var full = Path.Combine(dir.Trim(), exe);
                    if (File.Exists(full)) return full;
                }
                catch { }
            }
            return null;
        }

        private void LoadLastConfig()
        {
            if (!File.Exists(ConfigFile)) return;
            foreach (var line in File.ReadAllLines(ConfigFile))
            {
                var idx = line.IndexOf('=');
                if (idx <= 0) continue;
                var k = line.Substring(0, idx);
                var v = line.Substring(idx + 1);
                if (k == "HOST") HostBox.Text = v;
                else if (k == "PORT") PortBox.Text = v;
                else if (k == "USER") UserBox.Text = v;
                else if (k == "SOCKS") SocksBox.Text = v;
                else if (k == "SNI") SniBox.Text = v;
            }
        }

        private static void SaveLastConfig(string host, string port, string user, string socks, string sni)
        {
            var sb = new StringBuilder();
            sb.AppendLine($"HOST={host}");
            sb.AppendLine($"PORT={port}");
            sb.AppendLine($"USER={user}");
            sb.AppendLine($"SOCKS={socks}");
            sb.AppendLine($"SNI={sni}");
            File.WriteAllText(ConfigFile, sb.ToString());
        }

        private void SetFormEnabled(bool enabled)
        {
            HostBox.IsEnabled = enabled;
            PortBox.IsEnabled = enabled;
            UserBox.IsEnabled = enabled;
            PassBox.IsEnabled = enabled;
            PassPlainBox.IsEnabled = enabled;
            EyeBtn.IsEnabled = enabled;
            SocksBox.IsEnabled = enabled;
            SniBox.IsEnabled = enabled;
            SavePassToggle.IsEnabled = enabled;
            UnlockSavedBtn.IsEnabled = enabled;
            ConnectBtn.IsEnabled = enabled;
        }

        private void ShowFormError(string msg)
        {
            FormErrorText.Text = msg;
            FormErrorText.Visibility = Visibility.Visible;
            SetIndicatorState(IndicatorState.Error);
        }
    }
}
