using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace VOIDCORE.Windows.Features;

public sealed class ConnectionHistoryWindow : Window
{
    private readonly StackPanel _items = new();
    private readonly TextBlock _empty = new();

    public ConnectionHistoryWindow()
    {
        Title = "VOIDCORE · Connection History";
        Width = 780; Height = 650; MinWidth = 620; MinHeight = 480;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        Background = Brush("#100D18"); Foreground = Brushes.White;
        var root = new DockPanel { Margin = new Thickness(26) };
        Content = root;
        var header = new Grid { Margin = new Thickness(0, 0, 0, 20) };
        header.ColumnDefinitions.Add(new ColumnDefinition());
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var title = new StackPanel();
        title.Children.Add(new TextBlock { Text = "CONNECTION HISTORY", Foreground = Brush("#C7A5FF"), FontSize = 10, FontWeight = FontWeights.Bold });
        title.Children.Add(new TextBlock { Text = "Your recent VPN sessions", FontSize = 25, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 7, 0, 0) });
        header.Children.Add(title);
        var clear = new Button { Content = "Clear history", Height = 36, Padding = new Thickness(14, 0, 14, 0), Background = Brush("#30263F"), Foreground = Brushes.White, BorderBrush = Brush("#55406F"), VerticalAlignment = VerticalAlignment.Center };
        clear.Click += (_, _) =>
        {
            if (MessageBox.Show("Delete all saved connection history?", "VOIDCORE", MessageBoxButton.YesNo, MessageBoxImage.Warning) != MessageBoxResult.Yes) return;
            ConnectionHistoryStore.Clear();
            Render();
        };
        Grid.SetColumn(clear, 1); header.Children.Add(clear);
        DockPanel.SetDock(header, Dock.Top); root.Children.Add(header);

        var scroll = new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        scroll.Content = _items; root.Children.Add(scroll);
        _empty.Text = "No connection history yet.";
        _empty.Foreground = Brush("#A49AAF"); _empty.FontSize = 14;
        _empty.HorizontalAlignment = HorizontalAlignment.Center; _empty.Margin = new Thickness(0, 50, 0, 0);
        Render();
    }

    private void Render()
    {
        _items.Children.Clear();
        var entries = ConnectionHistoryStore.Load();
        if (entries.Count == 0) { _items.Children.Add(_empty); return; }
        foreach (var entry in entries)
        {
            var color = entry.Success ? "#78D7A0" : "#FF9B82";
            var card = new Border { Background = Brush("#171321"), BorderBrush = Brush("#292238"), BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(14), Padding = new Thickness(16), Margin = new Thickness(0, 0, 0, 10) };
            var grid = new Grid();
            grid.ColumnDefinitions.Add(new ColumnDefinition());
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            var details = new StackPanel();
            details.Children.Add(new TextBlock { Text = entry.Mode, Foreground = Brushes.White, FontSize = 15, FontWeight = FontWeights.SemiBold });
            details.Children.Add(new TextBlock { Text = $"{entry.StartedAt.ToLocalTime():yyyy-MM-dd  HH:mm:ss}  ·  {entry.DurationSeconds}s", Foreground = Brush("#A49AAF"), FontSize = 11, Margin = new Thickness(0, 5, 0, 0) });
            if (!entry.Success && !string.IsNullOrWhiteSpace(entry.Reason))
                details.Children.Add(new TextBlock { Text = entry.Reason, Foreground = Brush("#FFB49E"), FontSize = 11, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 5, 0, 0) });
            grid.Children.Add(details);
            var status = new TextBlock { Text = entry.Success ? "SUCCESS" : "FAILED", Foreground = Brush(color), FontSize = 10, FontWeight = FontWeights.Bold, VerticalAlignment = VerticalAlignment.Center };
            Grid.SetColumn(status, 1); grid.Children.Add(status);
            card.Child = grid; _items.Children.Add(card);
        }
    }

    private static SolidColorBrush Brush(string value) => new((Color)ColorConverter.ConvertFromString(value));
}