using System.Security.Cryptography;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using VOIDCORE.Windows.Features;

namespace VOIDCORE.Windows;

public sealed class CloudflareSetupWindow : Window
{
    private readonly CloudflareSetupService _service = new();
    private readonly CloudflareTunnelRegistrar _registrar = new();
    private readonly PasswordBox _token = new();
    private readonly ComboBox _accounts = new();
    private readonly TextBlock _status = new();
    private readonly Button _verify = new() { Content = "Verify API token", Padding = new Thickness(16, 9, 16, 9) };
    private readonly Button _install = new() { Content = "Install VOIDCORE", Padding = new Thickness(16, 9, 16, 9), IsEnabled = false };
    private CloudflareIdentity? _identity;

    public CloudflareSetupWindow()
    {
        Title = "VOIDCORE Setup Wizard";
        Width = 650; Height = 610; MinWidth = 560; MinHeight = 520;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        Background = Brush("#0D0B14"); Foreground = Brushes.White;
        var root = new StackPanel { Margin = new Thickness(28) };
        root.Children.Add(new TextBlock { Text = "VOIDCORE SETUP WIZARD", Foreground = Brush("#C7A5FF"), FontSize = 11, FontWeight = FontWeights.Bold });
        root.Children.Add(new TextBlock { Text = "Connect your Cloudflare account", FontSize = 27, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 8, 0, 6) });
        root.Children.Add(new TextBlock { Text = "Verify an API token, select an account, then deploy the VOIDCORE Worker and Pages project.", Foreground = Brush("#A49AAF"), TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 0, 0, 22) });
        root.Children.Add(new TextBlock { Text = "CLOUDFLARE API TOKEN", Foreground = Brush("#C7A5FF"), FontWeight = FontWeights.Bold, FontSize = 10, Margin = new Thickness(0, 0, 0, 7) });
        _token.Margin = new Thickness(0, 0, 0, 10); _token.Padding = new Thickness(12); _token.Background = Brush("#171321"); _token.Foreground = Brushes.White;
        root.Children.Add(_token);
        var link = new Button { Content = "Create token in Cloudflare Dashboard", Background = Brushes.Transparent, BorderThickness = new Thickness(0), Foreground = Brush("#C7A5FF"), HorizontalAlignment = HorizontalAlignment.Left, Padding = new Thickness(0, 5, 0, 12) };
        link.Click += (_, _) => System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(CloudflareSetupService.TokenCreationUrl) { UseShellExecute = true });
        root.Children.Add(link);
        root.Children.Add(_verify);
        root.Children.Add(new TextBlock { Text = "CLOUDFLARE ACCOUNT", Foreground = Brush("#C7A5FF"), FontWeight = FontWeights.Bold, FontSize = 10, Margin = new Thickness(0, 20, 0, 7) });
        _accounts.IsEnabled = false; _accounts.Padding = new Thickness(8); _accounts.Background = Brush("#171321"); _accounts.Foreground = Brushes.White;
        root.Children.Add(_accounts);
        _install.Margin = new Thickness(0, 22, 0, 0); _install.Background = Brush("#6E3DB5"); _install.Foreground = Brushes.White;
        root.Children.Add(_install);
        _status.Text = "Step 1 of 3 · Verify your Cloudflare API token."; _status.Foreground = Brush("#A49AAF"); _status.TextWrapping = TextWrapping.Wrap; _status.Margin = new Thickness(0, 18, 0, 0);
        root.Children.Add(_status);
        Content = new Border { Padding = new Thickness(1), Background = Brush("#292238"), CornerRadius = new CornerRadius(20), Child = new Border { Background = Brush("#15111F"), CornerRadius = new CornerRadius(19), Padding = new Thickness(24), Child = root } };
        _verify.Click += Verify_Click;
        _install.Click += Install_Click;
    }

    private static SolidColorBrush Brush(string value) => new((Color)ColorConverter.ConvertFromString(value));

    private async void Verify_Click(object sender, RoutedEventArgs e)
    {
        _verify.IsEnabled = false;
        try
        {
            _service.SetToken(_token.Password);
            _status.Text = "Verifying token and retrieving accessible accounts…";
            _identity = await _service.VerifyAsync();
            _accounts.ItemsSource = _identity.Accounts;
            _accounts.DisplayMemberPath = nameof(CloudflareAccount.Name);
            _accounts.SelectedIndex = 0;
            _accounts.IsEnabled = true;
            _install.IsEnabled = true;
            _status.Text = $"Verified{(string.IsNullOrWhiteSpace(_identity.Email) ? "" : " · " + _identity.Email)} · {_identity.Accounts.Count} account(s) available.";
        }
        catch (Exception ex) { _status.Text = ex.Message; _install.IsEnabled = false; }
        finally { _verify.IsEnabled = true; }
    }

    private async void Install_Click(object sender, RoutedEventArgs e)
    {
        if (_accounts.SelectedItem is not CloudflareAccount account) return;
        _install.IsEnabled = false; _verify.IsEnabled = false; _token.IsEnabled = false; _accounts.IsEnabled = false;
        try
        {
            IProgress<string> progress = new Progress<string>(s => _status.Text = s);
            var uuid = Guid.NewGuid().ToString();
            var result = await _service.DeployAsync(account.Id, uuid, progress);
            progress.Report("Registering Cloudflare WARP account…");
            var warp = await _registrar.RegisterWarpAsync();
            progress.Report("Registering Cloudflare MASQUE account…");
            var masque = await _registrar.RegisterMasqueAsync();
            CloudflareSetupVault.Save(new WindowsCloudflareProfile(
                _token.Password, account.Id, account.Name, _identity?.Email ?? "",
                uuid, result.WorkerHost, result.PagesHost, warp, masque));
            _status.Text = $"Setup completed.\\nWorker: {result.WorkerHost}\\nPages: {result.PagesHost}\\nWARP: registered\\nMASQUE: registered\\n\\nCredentials are encrypted for this Windows user.";
            _install.Content = "Close";
            _install.IsEnabled = true;
            _install.Click -= Install_Click;
            _install.Click += (_, _) => Close();
        }
        catch (Exception ex)
        {
            _status.Text = "Setup could not finish: " + ex.Message;
            _verify.IsEnabled = true; _token.IsEnabled = true; _accounts.IsEnabled = true; _install.IsEnabled = true;
        }
    }

    protected override void OnClosed(EventArgs e) { _service.Dispose(); base.OnClosed(e); }
}
