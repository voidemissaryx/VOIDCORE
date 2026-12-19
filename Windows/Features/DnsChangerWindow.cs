using System.Net;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace VOIDCORE.Windows.Features;

public sealed class DnsChangerWindow : Window
{
    private readonly ComboBox _type = new();
    private readonly TextBox _servers = new();
    private readonly TextBlock _status = new();
    private bool _saved;

    public bool Saved => _saved;

    public DnsChangerWindow()
    {
        Title = "VOIDCORE · DNS Changer";
        Width = 650; Height = 570; MinWidth = 560; MinHeight = 500;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        Background = Brush("#100D18"); Foreground = Brushes.White;
        var root = new StackPanel { Margin = new Thickness(28) };
        Content = root;

        root.Children.Add(new TextBlock { Text = "DNS CHANGER", Foreground = Brush("#C7A5FF"), FontSize = 11, FontWeight = FontWeights.Bold });
        root.Children.Add(new TextBlock { Text = "Configure your DNS", FontSize = 27, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 8, 0, 4) });
        root.Children.Add(new TextBlock { Text = "Choose a DNS protocol and enter one or more resolver addresses. These settings are applied to the next VOIDCORE tunnel start.", Foreground = Brush("#A49AAF"), TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 0, 0, 22) });

        root.Children.Add(Label("PROTOCOL"));
        _type.Items.Add("DoH"); _type.Items.Add("DoQ"); _type.Items.Add("TCP"); _type.Items.Add("UDP");
        _type.Height = 40; _type.Background = Brush("#211A2D"); _type.Foreground = Brushes.White; _type.BorderBrush = Brush("#49365F");
        root.Children.Add(_type);
        root.Children.Add(Label("DNS SERVER ADDRESSES · ONE PER LINE"));
        _servers.AcceptsReturn = true; _servers.TextWrapping = TextWrapping.Wrap; _servers.VerticalScrollBarVisibility = ScrollBarVisibility.Auto;
        _servers.Height = 150; _servers.Margin = new Thickness(0, 0, 0, 14); _servers.Padding = new Thickness(12);
        _servers.Background = Brush("#0D0B14"); _servers.Foreground = Brush("#E8DFFF"); _servers.BorderBrush = Brush("#44365B");
        root.Children.Add(_servers);

        var examples = new TextBlock { Text = "Examples\nDoH: https://1.1.1.1/dns-query\nDoQ: quic://dns.adguard-dns.com\nTCP: tcp://8.8.8.8:53\nUDP: 9.9.9.9", Foreground = Brush("#91869F"), FontSize = 11, Margin = new Thickness(0, 0, 0, 16) };
        root.Children.Add(examples);
        _status.TextWrapping = TextWrapping.Wrap; _status.Foreground = Brush("#C7A5FF"); _status.Margin = new Thickness(0, 4, 0, 14); root.Children.Add(_status);

        var actions = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
        var clear = Button("Clear DNS", "#30263F"); clear.Click += (_, _) => { DnsProfileStore.Clear(); _type.SelectedItem = "DoH"; _servers.Text = string.Join(Environment.NewLine, DnsProfile.Default.Servers); _status.Text = "Custom DNS cleared. Default resolvers will be used on the next connection."; _saved = true; };
        var save = Button("Apply DNS", "#7442B8"); save.Margin = new Thickness(8, 0, 0, 0); save.Click += Save_Click;
        actions.Children.Add(clear); actions.Children.Add(save); root.Children.Add(actions);

        var current = DnsProfileStore.Load();
        _type.SelectedItem = current.Type;
        _servers.Text = string.Join(Environment.NewLine, current.Servers);
    }

    private void Save_Click(object? sender, RoutedEventArgs e)
    {
        var type = _type.SelectedItem as string ?? "DoH";
        var servers = _servers.Text.Split(new[] { '\r', '\n', ',', ';' }, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Distinct(StringComparer.OrdinalIgnoreCase).ToArray();
        if (servers.Length == 0) { _status.Text = "Enter at least one DNS server."; return; }
        foreach (var server in servers)
        {
            if (!IsValid(type, server)) { _status.Text = $"Invalid {type} resolver: {server}"; return; }
        }
        DnsProfileStore.Save(new DnsProfile(type, servers));
        _status.Text = "DNS profile saved. Disconnect and reconnect VOIDCORE to apply it to the active tunnel.";
        _saved = true;
    }

    private static bool IsValid(string type, string value)
    {
        if (type == "DoH") return Uri.TryCreate(value, UriKind.Absolute, out var u) && u.Scheme == "https";
        if (type == "DoQ") return value.StartsWith("quic://", StringComparison.OrdinalIgnoreCase) || Uri.CheckHostName(value) != UriHostNameType.Unknown;
        if (type == "TCP") return value.StartsWith("tcp://", StringComparison.OrdinalIgnoreCase) || IPAddress.TryParse(value, out _) || Uri.CheckHostName(value) != UriHostNameType.Unknown;
        return IPAddress.TryParse(value, out _);
    }

    private static TextBlock Label(string text) => new() { Text = text, Foreground = Brush("#C7A5FF"), FontSize = 10, FontWeight = FontWeights.Bold, Margin = new Thickness(0, 16, 0, 7) };
    private static SolidColorBrush Brush(string value) => new((Color)ColorConverter.ConvertFromString(value));
    private static Button Button(string text, string color) => new() { Content = text, MinWidth = 112, Height = 38, Padding = new Thickness(14, 0, 14, 0), Background = Brush(color), Foreground = Brushes.White, BorderBrush = Brush("#55406F"), FontWeight = FontWeights.SemiBold };
}