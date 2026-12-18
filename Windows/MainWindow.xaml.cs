using System.Windows;
using VOIDCORE.Windows.Auth;
using VOIDCORE.Windows.VpnBackend;

namespace VOIDCORE.Windows;

public partial class MainWindow : Window
{
    private readonly XrayBackend _backend = new();
    private readonly SharedPresenceClient _shared;
    private readonly System.Windows.Threading.DispatcherTimer _heartbeat = new() { Interval = TimeSpan.FromSeconds(30) };
    private readonly System.Windows.Threading.DispatcherTimer _countRefresh = new() { Interval = TimeSpan.FromSeconds(5) };

    public MainWindow()
    {
        InitializeComponent();
        _shared = new SharedPresenceClient();
        ConfigEditor.Text = _backend.LoadSavedConfig();
        _backend.StatusChanged += (_, status) => Dispatcher.Invoke(async () =>
        {
            DetailText.Text = status;
            if (status == "اتصال متوقف شد.")
            {
                _heartbeat.Stop();
                StatusText.Text = "DISCONNECTED";
                StatusText.Foreground = System.Windows.Media.Brushes.Orange;
                DisconnectButton.IsEnabled = false;
                ConnectButton.IsEnabled = _shared.IsSignedIn;
                await ReportPresenceAsync(false);
                await RefreshOnlineCountAsync();
            }
        });
        _heartbeat.Tick += async (_, _) => await ReportPresenceAsync(true);
        _countRefresh.Tick += async (_, _) => await RefreshOnlineCountAsync();
        if (_shared.IsSignedIn)
        {
            AccountStatusText.Text = "Saved VOIDCORE session found on this Windows account.";
            ConnectButton.IsEnabled = true;
            SignOutButton.IsEnabled = true;
            _ = RefreshOnlineCountAsync();
            _countRefresh.Start();
        }
        Closed += async (_, _) =>
        {
            _heartbeat.Stop();
            _countRefresh.Stop();
            try { await _shared.SetPresenceAsync(false); } catch { }
            _backend.Dispose();
            _shared.Dispose();
        };
    }

    private async void SignIn_Click(object sender, RoutedEventArgs e)
    {
        SignInButton.IsEnabled = false;
        AccountStatusText.Text = "Signing in…";
        try
        {
            await _shared.SignInAsync(EmailBox.Text, PasswordBox.Password);
            AccountStatusText.Text = "Signed in to your shared VOIDCORE account.";
            PasswordBox.Clear();
            ConnectButton.IsEnabled = true;
            SignOutButton.IsEnabled = true;
            _countRefresh.Start();
            await RefreshOnlineCountAsync();
        }
        catch (Exception ex) { AccountStatusText.Text = ex.Message; }
        finally { SignInButton.IsEnabled = true; }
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
        AccountStatusText.Text = "Signed out.";
        OnlineCountText.Text = "—";
        ConnectButton.IsEnabled = false;
        SignOutButton.IsEnabled = false;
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

    private async void Connect_Click(object sender, RoutedEventArgs e)
    {
        if (!_shared.IsSignedIn) { DetailText.Text = "Sign in with your Android VOIDCORE account first."; return; }
        ConnectButton.IsEnabled = false;
        DetailText.Text = "Validating profile and starting Xray…";
        try
        {
            // Validate/refresh the shared VOIDCORE session before starting a tunnel.
            await RefreshOnlineCountAsync();
            if (!_shared.IsSignedIn) throw new InvalidOperationException("Your VOIDCORE session expired. Sign in again.");
            await _backend.StartAsync(ConfigEditor.Text);
            StatusText.Text = "CONNECTED";
            StatusText.Foreground = System.Windows.Media.Brushes.LightGreen;
            DisconnectButton.IsEnabled = true;
            await ReportPresenceAsync(true);
            _heartbeat.Start();
            await RefreshOnlineCountAsync();
        }
        catch (Exception ex)
        {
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
