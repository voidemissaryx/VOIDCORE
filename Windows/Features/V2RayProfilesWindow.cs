using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace VOIDCORE.Windows.Features;

public sealed class V2RayProfilesWindow : Window
{
    private readonly ListBox _list = new();
    private readonly TextBox _import = new();
    private readonly TextBlock _status = new();
    private List<SavedProxyProfile> _profiles = [];
    private readonly Action<string> _select;

    public V2RayProfilesWindow(Action<string> select)
    {
        _select = select;
        Title = "VOIDCORE · V2RayNG";
        Width = 820; Height = 680; MinWidth = 650; MinHeight = 520;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        Background = Brush("#100D18"); Foreground = Brushes.White;
        var root = new Grid { Margin = new Thickness(26) };
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        Content = root;
        var header = new StackPanel { Margin = new Thickness(0, 0, 0, 16) };
        header.Children.Add(new TextBlock { Text = "V2RAYNG WORKSPACE", Foreground = Brush("#C7A5FF"), FontSize = 10, FontWeight = FontWeights.Bold });
        header.Children.Add(new TextBlock { Text = "Your proxy profiles", FontSize = 26, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 6, 0, 0) });
        Grid.SetRow(header, 0); root.Children.Add(header);
        _list.Background = Brush("#171321"); _list.Foreground = Brushes.White; _list.BorderBrush = Brush("#30263F"); _list.Margin = new Thickness(0, 0, 0, 16);
        _list.DisplayMemberPath = "Name";
        Grid.SetRow(_list, 1); root.Children.Add(_list);
        _import.AcceptsReturn = true; _import.TextWrapping = TextWrapping.Wrap; _import.VerticalScrollBarVisibility = ScrollBarVisibility.Auto;
        _import.Height = 90; _import.Margin = new Thickness(0, 0, 0, 10); _import.Padding = new Thickness(12);
        _import.Background = Brush("#0D0B14"); _import.Foreground = Brush("#E8DFFF"); _import.BorderBrush = Brush("#44365B");
        Grid.SetRow(_import, 2); root.Children.Add(_import);
        var footer = new StackPanel();
        _status.Foreground = Brush("#B9A9CE"); _status.Margin = new Thickness(0, 0, 0, 10); footer.Children.Add(_status);
        var buttons = new WrapPanel { HorizontalAlignment = HorizontalAlignment.Right };
        var import = Button("Import links", "#39265A"); import.Click += (_, _) => ImportLinks();
        var remove = Button("Remove selected", "#30263F"); remove.Margin = new Thickness(8, 0, 0, 0); remove.Click += (_, _) => RemoveSelected();
        var use = Button("Use profile", "#7442B8"); use.Margin = new Thickness(8, 0, 0, 0); use.Click += (_, _) => UseSelected();
        buttons.Children.Add(import); buttons.Children.Add(remove); buttons.Children.Add(use); footer.Children.Add(buttons);
        Grid.SetRow(footer, 3); root.Children.Add(footer);
        _profiles = ProxyProfileStore.Load(); Refresh();
    }

    private void ImportLinks()
    {
        var added = 0;
        foreach (var raw in _import.Text.Split(new[] { '\r', '\n', ' ', '\t' }, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
        {
            if (!raw.Contains("://")) continue;
            try
            {
                var uri = new Uri(raw);
                var name = string.IsNullOrWhiteSpace(uri.Fragment) ? $"{uri.Host}:{uri.Port}" : Uri.UnescapeDataString(uri.Fragment.TrimStart('#'));
                if (_profiles.Any(p => p.Link == raw)) continue;
                _profiles.Add(new SavedProxyProfile(Guid.NewGuid().ToString("N"), name, raw)); added++;
            }
            catch { }
        }
        ProxyProfileStore.Save(_profiles); Refresh();
        _status.Text = added == 0 ? "No new valid share links found." : $"Imported {added} profile(s).";
        _import.Clear();
    }

    private void RemoveSelected()
    {
        if (_list.SelectedItem is not SavedProxyProfile selected) return;
        _profiles.RemoveAll(p => p.Id == selected.Id); ProxyProfileStore.Save(_profiles); Refresh();
        _status.Text = "Profile removed.";
    }

    private void UseSelected()
    {
        if (_list.SelectedItem is not SavedProxyProfile selected) { _status.Text = "Select a profile first."; return; }
        _select(selected.Link); DialogResult = true; Close();
    }

    private void Refresh()
    {
        _list.ItemsSource = null; _list.ItemsSource = _profiles.ToList();
        if (_profiles.Count == 0) _status.Text = "Import VLESS, VMess, Trojan, Shadowsocks, SOCKS or HTTP share links below.";
    }

    private static Button Button(string text, string color) => new() { Content = text, Height = 38, Padding = new Thickness(14, 0, 14, 0), Background = Brush(color), Foreground = Brushes.White, BorderBrush = Brush("#55406F"), FontWeight = FontWeights.SemiBold };
    private static SolidColorBrush Brush(string value) => new((Color)ColorConverter.ConvertFromString(value));
}