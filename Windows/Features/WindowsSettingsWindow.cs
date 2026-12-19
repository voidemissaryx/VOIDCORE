using System.IO;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace VOIDCORE.Windows.Features;

public sealed record WindowsAppSettings(bool AutoReconnect = false, int MaxReconnectAttempts = 3, int RetryDelaySeconds = 4, bool ProxyOnly = false, int TunMtu = 1500);

public static class WindowsAppSettingsStore
{
    private static readonly string FilePath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "VOIDCORE", "windows-settings.json");

    public static WindowsAppSettings Load()
    {
        try
        {
            if (!File.Exists(FilePath)) return new WindowsAppSettings();
            var settings = JsonSerializer.Deserialize<WindowsAppSettings>(File.ReadAllText(FilePath))
                ?? new WindowsAppSettings();
            return new WindowsAppSettings(
                settings.AutoReconnect,
                Math.Clamp(settings.MaxReconnectAttempts, 1, 5),
                Math.Clamp(settings.RetryDelaySeconds, 2, 10),
                settings.ProxyOnly,
                settings.TunMtu is 1280 or 1400 or 1500 or 9000 ? settings.TunMtu : 1500);
        }
        catch { return new WindowsAppSettings(); }
    }

    public static void Save(WindowsAppSettings settings)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(FilePath)!);
        File.WriteAllText(FilePath, JsonSerializer.Serialize(settings, new JsonSerializerOptions { WriteIndented = true }));
    }
}

public sealed class WindowsSettingsWindow : Window
{
    private readonly CheckBox _autoReconnect;
    private readonly ComboBox _attempts;
    private readonly ComboBox _delay;
    private readonly CheckBox _proxyOnly;
    private readonly ComboBox _mtu;

    public WindowsSettingsWindow()
    {
        var current = WindowsAppSettingsStore.Load();
        Title = "VOIDCORE • Settings";
        Width = 560;
        Height = 560;
        MinWidth = 500;
        MinHeight = 380;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        Background = Brush("#0D0B14");
        Foreground = Brushes.White;
        ResizeMode = ResizeMode.NoResize;

        var root = new DockPanel { Margin = new Thickness(26) };
        Content = root;

        var header = new StackPanel { Margin = new Thickness(0, 0, 0, 22) };
        DockPanel.SetDock(header, Dock.Top);
        root.Children.Add(header);
        header.Children.Add(new TextBlock { Text = "PREFERENCES", Foreground = Brush("#C7A5FF"), FontSize = 11, FontWeight = FontWeights.Bold });
        header.Children.Add(new TextBlock { Text = "Windows settings", FontSize = 27, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 7, 0, 4) });
        header.Children.Add(new TextBlock { Text = "Configure how VOIDCORE behaves when the Xray process unexpectedly exits.", Foreground = Brush("#A49AAF"), TextWrapping = TextWrapping.Wrap });

        var body = new StackPanel();
        _proxyOnly = new CheckBox
        {
            Content = "Proxy Only mode (no system-wide TUN)",
            IsChecked = current.ProxyOnly,
            Foreground = Brushes.White,
            FontSize = 14,
            Margin = new Thickness(0, 0, 0, 8)
        };
        body.Children.Add(_proxyOnly);
        body.Children.Add(new TextBlock
        {
            Text = "Proxy Only exposes local SOCKS5 at 127.0.0.1:10808 and HTTP at 127.0.0.1:10809. Configure individual apps to use one of these proxies.",
            Foreground = Brush("#A49AAF"), FontSize = 11, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 0, 0, 18)
        });
        body.Children.Add(new TextBlock { Text = "TUN MTU (ignored in Proxy Only mode)", Foreground = Brush("#C7A5FF"), FontWeight = FontWeights.SemiBold });
        _mtu = MakeCombo(["1280", "1400", "1500", "9000"], current.TunMtu.ToString());
        body.Children.Add(_mtu);
        _autoReconnect = new CheckBox
        {
            Content = "Automatically reconnect after an unexpected disconnect",
            IsChecked = current.AutoReconnect,
            Foreground = Brushes.White,
            FontSize = 14,
            Margin = new Thickness(0, 8, 0, 18)
        };
        body.Children.Add(_autoReconnect);
        body.Children.Add(new TextBlock { Text = "Maximum retry attempts", Foreground = Brush("#C7A5FF"), FontWeight = FontWeights.SemiBold });
        _attempts = MakeCombo(["1", "2", "3", "5"], current.MaxReconnectAttempts.ToString());
        body.Children.Add(_attempts);
        body.Children.Add(new TextBlock { Text = "Delay between attempts", Foreground = Brush("#C7A5FF"), FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 16, 0, 0) });
        _delay = MakeCombo(["2", "4", "6", "10"], current.RetryDelaySeconds.ToString());
        body.Children.Add(_delay);
        body.Children.Add(new TextBlock
        {
            Text = "Automatic retry is disabled by default. It only retries the saved profile after an unexpected Xray exit; it does not retry after you manually disconnect.",
            Foreground = Brush("#A49AAF"), FontSize = 11, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 20, 0, 0)
        });

        var footer = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
        DockPanel.SetDock(footer, Dock.Bottom);
        root.Children.Add(footer);
        root.Children.Add(body);
        var save = new Button { Content = "Save settings", Padding = new Thickness(18, 9, 18, 9), Background = Brush("#7B42C8"), Foreground = Brushes.White, BorderThickness = new Thickness(0) };
        save.Click += (_, _) => SaveSettings();
        footer.Children.Add(save);
        var close = new Button { Content = "Close", Padding = new Thickness(18, 9, 18, 9), Margin = new Thickness(10, 0, 0, 0) };
        close.Click += (_, _) => Close();
        footer.Children.Add(close);
    }

    private static ComboBox MakeCombo(string[] values, string selected)
    {
        var combo = new ComboBox { Width = 120, Height = 34, Margin = new Thickness(0, 7, 0, 0), ItemsSource = values, SelectedItem = values.Contains(selected) ? selected : values[0] };
        return combo;
    }

    private void SaveSettings()
    {
        if (!int.TryParse(_attempts.SelectedItem?.ToString(), out var attempts) ||
            !int.TryParse(_delay.SelectedItem?.ToString(), out var delay))
        {
            MessageBox.Show(this, "Select valid retry settings.", "VOIDCORE", MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }
        if (!int.TryParse(_mtu.SelectedItem?.ToString(), out var mtu))
        {
            MessageBox.Show(this, "Select a valid TUN MTU.", "VOIDCORE", MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }
        WindowsAppSettingsStore.Save(new WindowsAppSettings(
            _autoReconnect.IsChecked == true, attempts, delay, _proxyOnly.IsChecked == true, mtu));
        MessageBox.Show(this, "Settings saved.", "VOIDCORE", MessageBoxButton.OK, MessageBoxImage.Information);
        Close();
    }

    private static SolidColorBrush Brush(string color) => new((Color)ColorConverter.ConvertFromString(color));
}
