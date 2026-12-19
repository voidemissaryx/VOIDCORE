using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using VOIDCORE.Windows.VpnBackend;

namespace VOIDCORE.Windows.Features;

public sealed class IpChangerWindow : Window
{
    private readonly XrayBackend _backend;
    private readonly Func<Task> _reconnect;
    private readonly PublicIpService _ipService = new();
    private readonly TextBlock _ipText = new();
    private readonly TextBlock _locationText = new();
    private readonly TextBlock _statusText = new();
    private readonly Button _refreshButton = new();
    private readonly Button _changeButton = new();

    public IpChangerWindow(XrayBackend backend, Func<Task> reconnect)
    {
        _backend = backend;
        _reconnect = reconnect;
        Title = "VOIDCORE · IP Changer";
        Width = 620;
        Height = 430;
        MinWidth = 560;
        MinHeight = 380;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        Background = Brush("#0D0B14");
        Foreground = Brushes.White;
        ResizeMode = ResizeMode.CanResize;

        var root = new Grid { Margin = new Thickness(26) };
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        Content = root;

        var heading = new StackPanel { Margin = new Thickness(0, 0, 0, 20) };
        heading.Children.Add(new TextBlock
        {
            Text = "IP CHANGER",
            Foreground = Brush("#C7A5FF"),
            FontSize = 11,
            FontWeight = FontWeights.Bold
        });
        heading.Children.Add(new TextBlock
        {
            Text = "Public IP address",
            FontSize = 27,
            FontWeight = FontWeights.SemiBold,
            Margin = new Thickness(0, 7, 0, 4)
        });
        heading.Children.Add(new TextBlock
        {
            Text = "Check the real public exit IP, then reconnect the active VOIDCORE tunnel.",
            Foreground = Brush("#A49AAF"),
            FontSize = 12,
            TextWrapping = TextWrapping.Wrap
        });
        root.Children.Add(heading);

        var card = new Border
        {
            Background = Brush("#171321"),
            BorderBrush = Brush("#292238"),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(18),
            Padding = new Thickness(22),
            Margin = new Thickness(0, 0, 0, 18)
        };
        Grid.SetRow(card, 1);
        root.Children.Add(card);

        var content = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        card.Child = content;
        content.Children.Add(new TextBlock
        {
            Text = "CURRENT EXIT IP",
            Foreground = Brush("#A49AAF"),
            FontSize = 10,
            FontWeight = FontWeights.Bold
        });
        _ipText.Text = "— — — —";
        _ipText.FontSize = 31;
        _ipText.FontWeight = FontWeights.Bold;
        _ipText.Foreground = Brush("#D8C1FF");
        _ipText.Margin = new Thickness(0, 12, 0, 5);
        content.Children.Add(_ipText);
        _locationText.Text = "Connect VOIDCORE to check your public IP.";
        _locationText.Foreground = Brush("#A49AAF");
        _locationText.FontSize = 12;
        content.Children.Add(_locationText);

        _statusText.Text = "Ready";
        _statusText.Foreground = Brush("#C7A5FF");
        _statusText.FontSize = 11;
        _statusText.Margin = new Thickness(0, 18, 0, 0);
        content.Children.Add(_statusText);

        var actions = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Left };
        Grid.SetRow(actions, 2);
        root.Children.Add(actions);
        _refreshButton.Content = "Refresh IP";
        _refreshButton.Width = 125;
        _refreshButton.Margin = new Thickness(0, 0, 10, 0);
        _refreshButton.Click += async (_, _) => await RefreshAsync();
        actions.Children.Add(_refreshButton);
        _changeButton.Content = "Change IP";
        _changeButton.Width = 145;
        _changeButton.Background = Brush("#7B42C8");
        _changeButton.Click += async (_, _) => await ChangeIpAsync();
        actions.Children.Add(_changeButton);

        Loaded += async (_, _) => await RefreshAsync();
    }

    private async Task RefreshAsync()
    {
        _refreshButton.IsEnabled = false;
        _statusText.Text = "Checking public IP…";
        try
        {
            var info = await _ipService.GetAsync();
            _ipText.Text = info.Address;
            _locationText.Text = string.Join(" · ", new[] { info.City, info.Country }.Where(x => !string.IsNullOrWhiteSpace(x)));
            if (string.IsNullOrWhiteSpace(_locationText.Text)) _locationText.Text = "Public IP address";
            _statusText.Text = "IP information refreshed.";
        }
        catch (Exception ex)
        {
            _statusText.Text = ex.Message;
        }
        finally { _refreshButton.IsEnabled = true; }
    }

    private async Task ChangeIpAsync()
    {
        if (!_backend.IsRunning)
        {
            _statusText.Text = "Connect VOIDCORE VPN before changing the exit IP.";
            return;
        }

        _changeButton.IsEnabled = false;
        _refreshButton.IsEnabled = false;
        try
        {
            var before = await _ipService.GetAsync();
            _statusText.Text = "Reconnecting the VPN tunnel…";
            await _reconnect();
            var after = await _ipService.GetAsync();
            _ipText.Text = after.Address;
            _locationText.Text = string.Join(" · ", new[] { after.City, after.Country }.Where(x => !string.IsNullOrWhiteSpace(x)));
            _statusText.Text = before.Address == after.Address
                ? "Reconnected successfully. The VPN provider assigned the same exit IP."
                : $"Public IP changed: {before.Address} → {after.Address}";
        }
        catch (Exception ex)
        {
            _statusText.Text = $"Could not change IP: {ex.Message}";
        }
        finally
        {
            _changeButton.IsEnabled = true;
            _refreshButton.IsEnabled = true;
        }
    }

    private static SolidColorBrush Brush(string color) => new((Color)ColorConverter.ConvertFromString(color));
}
