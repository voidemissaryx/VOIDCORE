using System.IO;
using System.Windows;
using System.Windows.Media.Imaging;
using VOIDCORE.Windows.Auth;
using VOIDCORE.Windows.Features;
using VOIDCORE.Windows.VpnBackend;

namespace VOIDCORE.Windows;

public partial class MainWindow : Window
{
    private readonly XrayBackend _backend = new();
    private readonly SharedPresenceClient _shared;
    private readonly System.Windows.Threading.DispatcherTimer _heartbeat = new() { Interval = TimeSpan.FromSeconds(30) };
    private readonly System.Windows.Threading.DispatcherTimer _countRefresh = new() { Interval = TimeSpan.FromSeconds(5) };
    private readonly System.Windows.Threading.DispatcherTimer _telemetryTimer = new() { Interval = TimeSpan.FromSeconds(2) };
    private readonly ConnectionTelemetryService _telemetry = new();
    private bool _telemetrySampling;
    private bool _creatingAccount;
    private bool _signInCodeSent;
    private DateTime? _connectionStartedAt;
    private Window? _activeEmbeddedWindow;

    public MainWindow()
    {
        InitializeComponent();
        LoadApplicationLogo();
        EmbeddedLogoImage.Source = AppLogoImage.Source;
        _shared = new SharedPresenceClient();
        ConfigEditor.Text = _backend.LoadSavedConfig();
        _backend.StatusChanged += (_, status) => Dispatcher.Invoke(async () =>
        {
            DetailText.Text = status;
            if (status.StartsWith("Xray اجرا شد", StringComparison.Ordinal))
            {
                StatusText.Text = "CONNECTED";
                StatusText.Foreground = System.Windows.Media.Brushes.LightGreen;
                DisconnectButton.IsEnabled = true;
                ConnectButton.IsEnabled = false;
                _heartbeat.Start();
                _telemetryTimer.Start();
                await RefreshTelemetryAsync();
                await ReportPresenceAsync(true);
                await RefreshOnlineCountAsync();
            }
            if (status == "اتصال متوقف شد.")
            {
                _heartbeat.Stop();
                _telemetryTimer.Stop();
                _telemetry.Reset();
                ResetTelemetryUi();
                StatusText.Text = "DISCONNECTED";
                StatusText.Foreground = System.Windows.Media.Brushes.Orange;
                DisconnectButton.IsEnabled = false;
                ConnectButton.IsEnabled = _shared.IsSignedIn;
                await ReportPresenceAsync(false);
                await RefreshOnlineCountAsync();
            }
        });
        _backend.UnexpectedExit += (_, exitCode) => Dispatcher.Invoke(async () => await HandleUnexpectedExitAsync(exitCode));
        _heartbeat.Tick += async (_, _) => await ReportPresenceAsync(true);
        _telemetryTimer.Tick += async (_, _) => await RefreshTelemetryAsync();
        _countRefresh.Tick += async (_, _) => await RefreshOnlineCountAsync();
        if (_shared.IsSignedIn)
        {
            SetAuthenticatedUi();
            _ = RefreshOnlineCountAsync();
            _countRefresh.Start();
        }
        Closed += async (_, _) =>
        {
            _heartbeat.Stop();
            _countRefresh.Stop();
            _telemetryTimer.Stop();
            FinishConnectionHistory("Application closed.");
            try { await _shared.SetPresenceAsync(false); } catch { }
            _backend.Dispose();
            _shared.Dispose();
        };
    }

    private void LoadApplicationLogo()
    {
        const string resourceName = "VOIDCORE.Windows.Assets.voidcore-logo.png.base64";
        using var resource = typeof(MainWindow).Assembly.GetManifestResourceStream(resourceName);
        if (resource is null) return;
        using var reader = new StreamReader(resource);
        var imageBytes = Convert.FromBase64String(reader.ReadToEnd().Trim());
        using var imageStream = new MemoryStream(imageBytes);
        var bitmap = new BitmapImage();
        bitmap.BeginInit();
        bitmap.CacheOption = BitmapCacheOption.OnLoad;
        bitmap.StreamSource = imageStream;
        bitmap.EndInit();
        bitmap.Freeze();
        AppLogoImage.Source = bitmap;
        Icon = bitmap;
    }

    private void SetAuthenticatedUi()
    {
        AuthPanel.Visibility = Visibility.Collapsed;
        _ = RefreshAdminAccessAsync();
        SignOutButton.IsEnabled = true;
        ConnectButton.IsEnabled = true;
        _countRefresh.Start();
    }

    private void ResetAuthUi()
    {
        _creatingAccount = false;
        _signInCodeSent = false;
        PasswordBox.ToolTip = "Password";
        ConfirmPasswordBox.ToolTip = "Confirm password";
        AdminButton.Visibility = Visibility.Collapsed;
        AuthPanel.Visibility = Visibility.Visible;
        UsernameBox.Visibility = Visibility.Collapsed;
        ConfirmPasswordBox.Visibility = Visibility.Collapsed;
        PasswordBox.Visibility = Visibility.Visible;
        VerificationCodeBox.Visibility = Visibility.Collapsed;
        SignInButton.Visibility = Visibility.Visible;
        SignInButton.IsEnabled = true;
        CreateAccountButton.Visibility = Visibility.Collapsed;
        CreateAccountButton.IsEnabled = true;
        VerifyButton.Visibility = Visibility.Collapsed;
        ResendCodeButton.Visibility = Visibility.Collapsed;
        ForgotPasswordButton.Visibility = Visibility.Visible;
        SendSignInCodeButton.Visibility = Visibility.Visible;
        SendRecoveryButton.Visibility = Visibility.Collapsed;
        ResetPasswordButton.Visibility = Visibility.Collapsed;
        BackToSignInButton.Visibility = Visibility.Collapsed;
        PasswordHintText.Visibility = Visibility.Collapsed;
        ForgotPasswordButton.IsEnabled = true;
        SendSignInCodeButton.IsEnabled = true;
        SwitchAuthModeButton.Visibility = Visibility.Visible;
        SwitchAuthModeButton.Content = "Create an account";
        AuthTitleText.Text = "Welcome back.";
        AuthSubtitleText.Text = "Sign in to access your VOIDCORE account.";
        PasswordBox.Clear();
        ConfirmPasswordBox.Clear();
        VerificationCodeBox.Clear();
        AccountStatusText.Text = "Use your shared VOIDCORE account on every device.";
    }

    private void SwitchAuthMode_Click(object sender, RoutedEventArgs e)
    {
        _creatingAccount = !_creatingAccount;
        _signInCodeSent = false;
        ForgotPasswordButton.Visibility = _creatingAccount ? Visibility.Collapsed : Visibility.Visible;
        SendSignInCodeButton.Visibility = _creatingAccount ? Visibility.Collapsed : Visibility.Visible;
        SendRecoveryButton.Visibility = Visibility.Collapsed;
        ResetPasswordButton.Visibility = Visibility.Collapsed;
        BackToSignInButton.Visibility = Visibility.Collapsed;
        UsernameBox.Visibility = _creatingAccount ? Visibility.Visible : Visibility.Collapsed;
        ConfirmPasswordBox.Visibility = _creatingAccount ? Visibility.Visible : Visibility.Collapsed;
        SignInButton.Visibility = _creatingAccount ? Visibility.Collapsed : Visibility.Visible;
        CreateAccountButton.Visibility = _creatingAccount ? Visibility.Visible : Visibility.Collapsed;
        VerifyButton.Visibility = Visibility.Collapsed;
        VerificationCodeBox.Visibility = Visibility.Collapsed;
        ResendCodeButton.Visibility = Visibility.Collapsed;
        SwitchAuthModeButton.Visibility = Visibility.Visible;
        SwitchAuthModeButton.Content = _creatingAccount ? "Back to sign in" : "Create an account";
        AuthTitleText.Text = _creatingAccount ? "Create your account." : "Welcome back.";
        AuthSubtitleText.Text = _creatingAccount ? "Your VOIDCORE account." : "Sign in to access your VOIDCORE account.";
        AccountStatusText.Text = "Use your shared VOIDCORE account on every device.";
    }

    private void ForgotPassword_Click(object sender, RoutedEventArgs e)
    {
        _creatingAccount = false;
        PasswordBox.Clear(); ConfirmPasswordBox.Clear(); VerificationCodeBox.Clear();
        UsernameBox.Visibility = Visibility.Collapsed;
        PasswordBox.Visibility = Visibility.Collapsed;
        ConfirmPasswordBox.Visibility = Visibility.Collapsed;
        VerificationCodeBox.Visibility = Visibility.Collapsed;
        SignInButton.Visibility = Visibility.Collapsed;
        CreateAccountButton.Visibility = Visibility.Collapsed;
        VerifyButton.Visibility = Visibility.Collapsed;
        ResendCodeButton.Visibility = Visibility.Collapsed;
        SwitchAuthModeButton.Visibility = Visibility.Collapsed;
        ForgotPasswordButton.Visibility = Visibility.Collapsed;
        SendSignInCodeButton.Visibility = Visibility.Collapsed;
        SendRecoveryButton.Visibility = Visibility.Visible;
        ResetPasswordButton.Visibility = Visibility.Collapsed;
        BackToSignInButton.Visibility = Visibility.Visible;
        AuthTitleText.Text = "Reset your password.";
        AuthSubtitleText.Text = "We will send a 6-digit recovery code to your Gmail address.";
        AccountStatusText.Text = "Enter the email linked to your VOIDCORE account.";
    }

    private void BackToSignIn_Click(object sender, RoutedEventArgs e) => ResetAuthUi();

    private async void SendRecovery_Click(object sender, RoutedEventArgs e)
    {
        SendRecoveryButton.IsEnabled = false;
        try
        {
            await _shared.SendPasswordResetAsync(EmailBox.Text);
            VerificationCodeBox.Visibility = Visibility.Visible;
            PasswordBox.Visibility = Visibility.Visible;
            ConfirmPasswordBox.Visibility = Visibility.Visible;
            PasswordHintText.Visibility = Visibility.Visible;
            SendRecoveryButton.Visibility = Visibility.Collapsed;
            ResetPasswordButton.Visibility = Visibility.Visible;
            AuthSubtitleText.Text = "Enter the 6-digit recovery code and choose a new password.";
            PasswordBox.ToolTip = "New password";
            ConfirmPasswordBox.ToolTip = "Confirm new password";
            AccountStatusText.Text = "Recovery code sent. Check Inbox and Spam/Junk.";
        }
        catch (Exception ex) { AccountStatusText.Text = ex.Message; }
        finally { SendRecoveryButton.IsEnabled = true; }
    }

    private async void ResetPassword_Click(object sender, RoutedEventArgs e)
    {
        ResetPasswordButton.IsEnabled = false;
        try
        {
            if (PasswordBox.Password != ConfirmPasswordBox.Password)
                throw new InvalidOperationException("Passwords do not match.");
            await _shared.ResetPasswordWithCodeAsync(EmailBox.Text, VerificationCodeBox.Text, PasswordBox.Password);
            AccountStatusText.Text = "Password changed. Your account is ready.";
            SetAuthenticatedUi();
            await RefreshOnlineCountAsync();
        }
        catch (Exception ex) { AccountStatusText.Text = ex.Message; }
        finally { ResetPasswordButton.IsEnabled = true; }
    }

    private async void SendSignInCode_Click(object sender, RoutedEventArgs e)
    {
        SendSignInCodeButton.IsEnabled = false;
        try
        {
            await _shared.SendSignInCodeAsync(EmailBox.Text);
            _signInCodeSent = true;
            PasswordBox.Visibility = Visibility.Collapsed;
            VerificationCodeBox.Visibility = Visibility.Visible;
            SignInButton.Visibility = Visibility.Collapsed;
            CreateAccountButton.Visibility = Visibility.Collapsed;
            VerifyButton.Visibility = Visibility.Visible;
            VerifyButton.Content = "Verify and sign in";
            ResendCodeButton.Visibility = Visibility.Visible;
            SwitchAuthModeButton.Visibility = Visibility.Collapsed;
            ForgotPasswordButton.Visibility = Visibility.Collapsed;
            SendSignInCodeButton.Visibility = Visibility.Collapsed;
            BackToSignInButton.Visibility = Visibility.Visible;
            AuthTitleText.Text = "Check your email.";
            AuthSubtitleText.Text = "Enter the 6-digit sign-in code sent to your Gmail address.";
            AccountStatusText.Text = "A sign-in code has been sent.";
        }
        catch (Exception ex) { AccountStatusText.Text = ex.Message; }
        finally { SendSignInCodeButton.IsEnabled = true; }
    }

    private async void SignIn_Click(object sender, RoutedEventArgs e)
    {
        SignInButton.IsEnabled = false;
        AccountStatusText.Text = "Signing in…";
        try
        {
            await _shared.SignInAsync(EmailBox.Text, PasswordBox.Password);
            PasswordBox.Clear();
            AccountStatusText.Text = "Signed in to your shared VOIDCORE account.";
            SetAuthenticatedUi();
            await RefreshOnlineCountAsync();
        }
        catch (Exception ex) { AccountStatusText.Text = ex.Message; }
        finally { SignInButton.IsEnabled = true; }
    }

    private async void CreateAccount_Click(object sender, RoutedEventArgs e)
    {
        CreateAccountButton.IsEnabled = false;
        AccountStatusText.Text = "Creating your VOIDCORE account…";
        try
        {
            if (PasswordBox.Password != ConfirmPasswordBox.Password)
                throw new InvalidOperationException("Passwords do not match.");
            await _shared.SignUpAsync(UsernameBox.Text, EmailBox.Text, PasswordBox.Password);
                UsernameBox.Visibility = Visibility.Collapsed;
            PasswordBox.Visibility = Visibility.Collapsed;
            ConfirmPasswordBox.Visibility = Visibility.Collapsed;
            VerificationCodeBox.Visibility = Visibility.Visible;
            VerifyButton.Visibility = Visibility.Visible;
            CreateAccountButton.Visibility = Visibility.Collapsed;
            SignInButton.Visibility = Visibility.Collapsed;
            ResendCodeButton.Visibility = Visibility.Visible;
            SwitchAuthModeButton.Visibility = Visibility.Collapsed;
            AuthTitleText.Text = "Verify your email.";
            AuthSubtitleText.Text = "Enter the 6-digit code sent to your Gmail address.";
            AccountStatusText.Text = "Check your inbox and Spam/Junk folder.";
        }
        catch (Exception ex) { AccountStatusText.Text = ex.Message; }
        finally { CreateAccountButton.IsEnabled = true; }
    }

    private async void Verify_Click(object sender, RoutedEventArgs e)
    {
        VerifyButton.IsEnabled = false;
        AccountStatusText.Text = "Verifying your email…";
        try
        {
            if (_signInCodeSent)
                await _shared.VerifySignInCodeAsync(EmailBox.Text, VerificationCodeBox.Text);
            else
                await _shared.VerifySignUpAsync(EmailBox.Text, VerificationCodeBox.Text);
            _signInCodeSent = false;
            AccountStatusText.Text = "Email verified. Your VOIDCORE account is ready.";
            SetAuthenticatedUi();
            await RefreshOnlineCountAsync();
        }
        catch (Exception ex) { AccountStatusText.Text = ex.Message; }
        finally { VerifyButton.IsEnabled = true; }
    }

    private async void ResendCode_Click(object sender, RoutedEventArgs e)
    {
        ResendCodeButton.IsEnabled = false;
        try
        {
            if (_signInCodeSent)
                await _shared.SendSignInCodeAsync(EmailBox.Text);
            else
                await _shared.ResendSignUpCodeAsync(EmailBox.Text);
            AccountStatusText.Text = "A new verification code was sent. Check Inbox and Spam/Junk.";
        }
        catch (Exception ex) { AccountStatusText.Text = ex.Message; }
        finally { ResendCodeButton.IsEnabled = true; }
    }

    private async void SignOut_Click(object sender, RoutedEventArgs e)
    {
        if (_backend.IsRunning)
        {
            MessageBox.Show("Disconnect the VPN before signing out.", "VOIDCORE", MessageBoxButton.OK, MessageBoxImage.Information);
            return;
        }
        await _shared.SignOutAsync();
        _heartbeat.Stop();
        _countRefresh.Stop();
        SignOutButton.IsEnabled = false;
        ConnectButton.IsEnabled = false;
        OnlineCountText.Text = "—";
        ResetAuthUi();
        AccountStatusText.Text = "Signed out.";
    }

    private async Task RefreshTelemetryAsync()
    {
        if (_telemetrySampling || !_backend.IsRunning) return;
        _telemetrySampling = true;
        try
        {
            var proxyOnly = WindowsAppSettingsStore.Load().ProxyOnly;
            var snapshot = await _telemetry.SampleAsync(proxyOnly);
            if (!_backend.IsRunning)
            {
                ResetTelemetryUi();
                return;
            }
            if (proxyOnly)
            {
                PingValueText.Text = "N/A";
                LossValueText.Text = "N/A";
                JitterValueText.Text = "N/A";
            }
            else
            {
                PingValueText.Text = snapshot.PingMilliseconds is long ping ? $"{ping} ms" : "—";
                LossValueText.Text = $"{snapshot.PacketLossPercent:0.0}%";
                JitterValueText.Text = snapshot.JitterMilliseconds is double jitter ? $"{jitter:0.0} ms" : "—";
            }
            DownloadValueText.Text = snapshot.AdapterAvailable ? FormatRate(snapshot.DownloadBytesPerSecond) : "—";
            UploadValueText.Text = snapshot.AdapterAvailable ? FormatRate(snapshot.UploadBytesPerSecond) : "—";
            QualityValueText.Text = snapshot.Quality;
            QualityValueText.Foreground = snapshot.Quality switch
            {
                "Stable" => System.Windows.Media.Brushes.LightGreen,
                "Moderate" => System.Windows.Media.Brushes.Gold,
                "Unstable" or "No ICMP reply" => System.Windows.Media.Brushes.Orange,
                _ => System.Windows.Media.Brushes.LightGray
            };
        }
        catch
        {
            QualityValueText.Text = "Unavailable";
            QualityValueText.Foreground = System.Windows.Media.Brushes.LightGray;
        }
        finally
        {
            _telemetrySampling = false;
        }
    }

    private static string FormatRate(double bytesPerSecond)
    {
        if (bytesPerSecond >= 1024 * 1024) return $"{bytesPerSecond / (1024 * 1024):0.0} MB/s";
        if (bytesPerSecond >= 1024) return $"{bytesPerSecond / 1024:0.0} KB/s";
        return $"{bytesPerSecond:0} B/s";
    }

    private void ResetTelemetryUi()
    {
        PingValueText.Text = "—";
        LossValueText.Text = "—";
        JitterValueText.Text = "—";
        DownloadValueText.Text = "—";
        UploadValueText.Text = "—";
        QualityValueText.Text = "—";
        QualityValueText.Foreground = System.Windows.Media.Brushes.LightGray;
    }

    private void FinishConnectionHistory(string? reason)
    {
        if (_connectionStartedAt is not DateTime startedAt) return;
        var endedAt = DateTime.UtcNow;
        var success = reason is null || !reason.StartsWith("Unexpected", StringComparison.OrdinalIgnoreCase);
        ConnectionHistoryStore.Add(new ConnectionHistoryEntry(
            startedAt, endedAt, "Xray", success,
            Math.Max(0, (int)(endedAt - startedAt).TotalSeconds), reason));
        _connectionStartedAt = null;
    }

    private async Task HandleUnexpectedExitAsync(int exitCode)
    {
        FinishConnectionHistory($"Unexpected Xray exit (code {exitCode}).");
        _heartbeat.Stop();
        _telemetryTimer.Stop();
        _telemetry.Reset();
        ResetTelemetryUi();
        StatusText.Text = "DISCONNECTED";
        StatusText.Foreground = System.Windows.Media.Brushes.Orange;
        DisconnectButton.IsEnabled = false;
        ConnectButton.IsEnabled = _shared.IsSignedIn;
        await ReportPresenceAsync(false);

        var settings = WindowsAppSettingsStore.Load();
        if (!settings.AutoReconnect || !_shared.IsSignedIn) return;

        ConnectButton.IsEnabled = false;
        DetailText.Text = "Xray stopped unexpectedly. Automatic reconnect is enabled.";
        for (var attempt = 1; attempt <= settings.MaxReconnectAttempts; attempt++)
        {
            if (_backend.IsRunning) return;
            DetailText.Text = $"Reconnect attempt {attempt}/{settings.MaxReconnectAttempts}…";
            await Task.Delay(TimeSpan.FromSeconds(settings.RetryDelaySeconds));
            if (_backend.IsRunning) return;
            try
            {
                var savedConfig = _backend.LoadSavedConfig();
                if (string.IsNullOrWhiteSpace(savedConfig))
                    throw new InvalidOperationException("No saved VPN profile is available.");
                await _backend.StartAsync(savedConfig, DnsProfileStore.Load());
                _connectionStartedAt = DateTime.UtcNow;
                StatusText.Text = "CONNECTED";
                StatusText.Foreground = System.Windows.Media.Brushes.LightGreen;
                ConnectButton.IsEnabled = false;
                DisconnectButton.IsEnabled = true;
                _heartbeat.Start();
                await ReportPresenceAsync(true);
                DetailText.Text = "VPN automatically reconnected.";
                return;
            }
            catch (Exception ex)
            {
                DetailText.Text = $"Reconnect attempt failed: {ex.Message}";
            }
        }
        ConnectButton.IsEnabled = _shared.IsSignedIn;
        DetailText.Text = "Automatic reconnect stopped after the configured retry limit.";
    }

    private async Task RefreshOnlineCountAsync()
    {
        if (!_shared.IsSignedIn) return;
        try { OnlineCountText.Text = (await _shared.GetOnlineCountAsync()).ToString(); }
        catch { OnlineCountText.Text = "—"; }
    }

    private async Task ReportPresenceAsync(bool online)
    {
        try { await _shared.SetPresenceAsync(online); }
        catch (Exception ex) { DetailText.Text = ex.Message; }
    }


    private void OpenEmbeddedPage(Window page, string title, Action? afterClose = null)
    {
        if (_activeEmbeddedWindow is not null) _activeEmbeddedWindow.Close();
        if (page.Content is not UIElement pageContent)
        {
            page.Close();
            DetailText.Text = "This section could not be displayed.";
            return;
        }

        page.Content = null;
        page.Owner = this;
        page.ShowInTaskbar = false;
        EmbeddedPageTitle.Text = title;
        EmbeddedPageContent.Content = pageContent;
        EmbeddedPage.Visibility = Visibility.Visible;
        EmbeddedPage.Opacity = 0;
        EmbeddedPage.BeginAnimation(OpacityProperty,
            new System.Windows.Media.Animation.DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(190)));
        _activeEmbeddedWindow = page;
        page.Closed += (_, _) =>
        {
            if (!ReferenceEquals(_activeEmbeddedWindow, page)) return;
            EmbeddedPageContent.Content = null;
            EmbeddedPage.Visibility = Visibility.Collapsed;
            _activeEmbeddedWindow = null;
            afterClose?.Invoke();
        };
    }

    private void EmbeddedBack_Click(object sender, RoutedEventArgs e)
    {
        if (_activeEmbeddedWindow is not null) _activeEmbeddedWindow.Close();
        else EmbeddedPage.Visibility = Visibility.Collapsed;
    }

    private void Settings_Click(object sender, RoutedEventArgs e) =>
        OpenEmbeddedPage(new WindowsSettingsWindow(), "Settings");

    private async Task RefreshAdminAccessAsync()
    {
        AdminButton.Visibility = Visibility.Collapsed;
        if (!_shared.IsSignedIn) return;
        try
        {
            var access = await _shared.AdminRequestAsync("admin-users", new { action = "my-access" });
            if (!access.TryGetProperty("permissions", out var permissions)) return;
            var full = permissions.TryGetProperty("full_access", out var fullAccess) && fullAccess.ValueKind == System.Text.Json.JsonValueKind.True;
            var show = permissions.TryGetProperty("show_admin_panel", out var showPanel) && showPanel.ValueKind == System.Text.Json.JsonValueKind.True;
            AdminButton.Visibility = full || show ? Visibility.Visible : Visibility.Collapsed;
        }
        catch { AdminButton.Visibility = Visibility.Collapsed; }
    }

    private void Admin_Click(object sender, RoutedEventArgs e)
    {
        if (!_shared.IsSignedIn) return;
        var page = new AdminWindow(_shared);
        OpenEmbeddedPage(page, "Admin Center", () => _ = RefreshAdminAccessAsync());
        page.ActivateEmbedded();
    }

    private void SetupWizard_Click(object sender, RoutedEventArgs e)
    {
        if (!_shared.IsSignedIn) { DetailText.Text = "Sign in with your VOIDCORE account before setup."; return; }
        OpenEmbeddedPage(new CloudflareSetupWindow(), "Connection Setup");
    }

    private void IpChanger_Click(object sender, RoutedEventArgs e) =>
        OpenEmbeddedPage(new IpChangerWindow(_backend, ReconnectVpnAsync), "IP Changer");

    private async Task ReconnectVpnAsync()
    {
        if (!_shared.IsSignedIn) throw new InvalidOperationException("Sign in with your VOIDCORE account first.");
        if (!_backend.IsRunning) throw new InvalidOperationException("VOIDCORE VPN is not connected.");
        var savedConfig = _backend.LoadSavedConfig();
        if (string.IsNullOrWhiteSpace(savedConfig)) throw new InvalidOperationException("No saved VPN profile is available.");
        FinishConnectionHistory("VPN reconnected by IP Changer.");
        _backend.Stop();
        await Task.Delay(500);
        await _backend.StartAsync(savedConfig, DnsProfileStore.Load());
        _connectionStartedAt = DateTime.UtcNow;
        StatusText.Text = "CONNECTED";
        StatusText.Foreground = System.Windows.Media.Brushes.LightGreen;
        ConnectButton.IsEnabled = false;
        DisconnectButton.IsEnabled = true;
        _heartbeat.Start();
        await ReportPresenceAsync(true);
    }

    private void V2RayNG_Click(object sender, RoutedEventArgs e)
    {
        if (!_shared.IsSignedIn) { DetailText.Text = "Sign in with your VOIDCORE account first."; return; }
        OpenEmbeddedPage(new V2RayProfilesWindow(link =>
        {
            ConfigEditor.Text = link;
            DetailText.Text = "Profile selected. Press Connect to start the tunnel.";
        }), "V2RayNG");
    }

    private void ConnectionHistory_Click(object sender, RoutedEventArgs e)
    {
        if (!_shared.IsSignedIn) { DetailText.Text = "Sign in with your VOIDCORE account first."; return; }
        OpenEmbeddedPage(new ConnectionHistoryWindow(), "Connection History");
    }

    private void Routing_Click(object sender, RoutedEventArgs e)
    {
        if (!_shared.IsSignedIn) { DetailText.Text = "Sign in with your VOIDCORE account first."; return; }
        var page = new RoutingSettingsWindow();
        OpenEmbeddedPage(page, "Routing", () =>
        {
            if (page.Saved) DetailText.Text = "Routing rules saved. Reconnect VOIDCORE to apply them.";
        });
    }

    private void DnsChanger_Click(object sender, RoutedEventArgs e)
    {
        if (!_shared.IsSignedIn) { DetailText.Text = "Sign in with your VOIDCORE account first."; return; }
        var page = new DnsChangerWindow();
        OpenEmbeddedPage(page, "DNS Changer", () =>
        {
            if (page.Saved) DetailText.Text = "DNS profile saved. Reconnect VOIDCORE to apply the selected resolver.";
        });
    }

    private async void Connect_Click(object sender, RoutedEventArgs e)
    {
        if (!_shared.IsSignedIn) { DetailText.Text = "Sign in with your VOIDCORE account first."; return; }
        ConnectButton.IsEnabled = false;
        DetailText.Text = "Validating profile and starting Xray…";
        var attemptStarted = DateTime.UtcNow;
        try
        {
            await RefreshOnlineCountAsync();
            if (!_shared.IsSignedIn) throw new InvalidOperationException("Your VOIDCORE session expired. Sign in again.");
            var profileInput = ConfigEditor.Text.Trim();
            if (profileInput.Contains("://", StringComparison.Ordinal) && !profileInput.StartsWith("{", StringComparison.Ordinal))
            {
                profileInput = ProxyLinkParser.ToXrayJson(profileInput);
                ConfigEditor.Text = profileInput;
            }
            await _backend.StartAsync(profileInput, DnsProfileStore.Load());
            _connectionStartedAt = attemptStarted;
            var appSettings = WindowsAppSettingsStore.Load();
            DetailText.Text = appSettings.ProxyOnly
                ? "Proxy Only is active: SOCKS5 127.0.0.1:10808 · HTTP 127.0.0.1:10809"
                : $"VOIDCORE TUN is active (MTU {appSettings.TunMtu}). IPv6 leak protection is not available in this build.";
            StatusText.Text = "CONNECTED";
            StatusText.Foreground = System.Windows.Media.Brushes.LightGreen;
            DisconnectButton.IsEnabled = true;
            await ReportPresenceAsync(true);
            _heartbeat.Start();
            await RefreshOnlineCountAsync();
        }
        catch (Exception ex)
        {
            var failedAt = DateTime.UtcNow;
            ConnectionHistoryStore.Add(new ConnectionHistoryEntry(
                attemptStarted, failedAt, "Xray", false,
                Math.Max(0, (int)(failedAt - attemptStarted).TotalSeconds), ex.Message));
            _connectionStartedAt = null;
            StatusText.Text = "DISCONNECTED";
            StatusText.Foreground = System.Windows.Media.Brushes.Orange;
            DetailText.Text = ex.Message;
            ConnectButton.IsEnabled = true;
        }
    }

    private async void Disconnect_Click(object sender, RoutedEventArgs e)
    {
        try
        {
            _heartbeat.Stop();
            _telemetryTimer.Stop();
            _telemetry.Reset();
            ResetTelemetryUi();
            FinishConnectionHistory("Disconnected by user.");
            _backend.Stop();
            await ReportPresenceAsync(false);
            StatusText.Text = "DISCONNECTED";
            StatusText.Foreground = System.Windows.Media.Brushes.Orange;
            DisconnectButton.IsEnabled = false;
            ConnectButton.IsEnabled = _shared.IsSignedIn;
            await RefreshOnlineCountAsync();
        }
        catch (Exception ex) { DetailText.Text = ex.Message; }
    }
}