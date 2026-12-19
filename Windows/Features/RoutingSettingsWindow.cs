using System.IO;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace VOIDCORE.Windows.Features;

public static class RoutingProfileStore
{
    private static readonly string PathName = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "VOIDCORE", "routing-profile.json");

    public static JsonObject Load()
    {
        try
        {
            if (!File.Exists(PathName)) return new JsonObject();
            return JsonNode.Parse(File.ReadAllText(PathName))?.AsObject() ?? new JsonObject();
        }
        catch { return new JsonObject(); }
    }

    public static void Save(JsonObject routing)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(PathName)!);
        File.WriteAllText(PathName, routing.ToJsonString(new JsonSerializerOptions { WriteIndented = true }));
    }
}

public sealed class RoutingSettingsWindow : System.Windows.Window
{
    private readonly System.Windows.Controls.TextBox _editor;
    public bool Saved { get; private set; }

    public RoutingSettingsWindow()
    {
        Title = "VOIDCORE • Routing";
        Width = 760; Height = 620;
        WindowStartupLocation = System.Windows.WindowStartupLocation.CenterOwner;
        Background = new System.Windows.Media.SolidColorBrush(System.Windows.Media.Color.FromRgb(17, 13, 24));
        Foreground = System.Windows.Media.Brushes.White;
        var root = new System.Windows.Controls.DockPanel { Margin = new System.Windows.Thickness(22) };
        Content = root;
        var header = new System.Windows.Controls.StackPanel { Margin = new System.Windows.Thickness(0, 0, 0, 14) };
        System.Windows.Controls.DockPanel.SetDock(header, System.Windows.Controls.Dock.Top);
        root.Children.Add(header);
        header.Children.Add(new System.Windows.Controls.TextBlock { Text = "Routing rules", FontSize = 24, FontWeight = System.Windows.FontWeights.Bold, Foreground = new System.Windows.Media.SolidColorBrush(System.Windows.Media.Color.FromRgb(216, 193, 255)) });
        header.Children.Add(new System.Windows.Controls.TextBlock { Text = "Edit the Xray routing object. Rules are applied to the next VPN connection.", Margin = new System.Windows.Thickness(0, 6, 0, 0), Foreground = new System.Windows.Media.SolidColorBrush(System.Windows.Media.Color.FromRgb(164, 154, 175)), TextWrapping = System.Windows.TextWrapping.Wrap });
        _editor = new System.Windows.Controls.TextBox {
            AcceptsReturn = true, AcceptsTab = true, TextWrapping = System.Windows.TextWrapping.NoWrap,
            VerticalScrollBarVisibility = System.Windows.Controls.ScrollBarVisibility.Auto,
            HorizontalScrollBarVisibility = System.Windows.Controls.ScrollBarVisibility.Auto,
            FontFamily = new System.Windows.Media.FontFamily("Cascadia Code"), FontSize = 13,
            Background = new System.Windows.Media.SolidColorBrush(System.Windows.Media.Color.FromRgb(27, 21, 38)),
            Foreground = System.Windows.Media.Brushes.White, BorderBrush = new System.Windows.Media.SolidColorBrush(System.Windows.Media.Color.FromRgb(83, 61, 112)),
            Padding = new System.Windows.Thickness(12), Text = RoutingProfileStore.Load().ToJsonString(new JsonSerializerOptions { WriteIndented = true })
        };
        root.Children.Add(_editor);
        var footer = new System.Windows.Controls.StackPanel { Orientation = System.Windows.Controls.Orientation.Horizontal, HorizontalAlignment = System.Windows.HorizontalAlignment.Right, Margin = new System.Windows.Thickness(0, 14, 0, 0) };
        System.Windows.Controls.DockPanel.SetDock(footer, System.Windows.Controls.Dock.Bottom);
        root.Children.Add(footer);
        var save = new System.Windows.Controls.Button { Content = "Save routing", Padding = new System.Windows.Thickness(18, 9, 18, 9), Background = new System.Windows.Media.SolidColorBrush(System.Windows.Media.Color.FromRgb(110, 61, 181)), Foreground = System.Windows.Media.Brushes.White, BorderThickness = new System.Windows.Thickness(0) };
        save.Click += (_, _) => SaveRouting();
        footer.Children.Add(save);
        var close = new System.Windows.Controls.Button { Content = "Close", Padding = new System.Windows.Thickness(18, 9, 18, 9), Margin = new System.Windows.Thickness(10, 0, 0, 0) };
        close.Click += (_, _) => Close();
        footer.Children.Add(close);
    }

    private void SaveRouting()
    {
        try
        {
            var parsed = JsonNode.Parse(_editor.Text)?.AsObject()
                ?? throw new JsonException("Routing must be a JSON object.");
            RoutingProfileStore.Save(parsed);
            Saved = true;
            System.Windows.MessageBox.Show(this, "Routing profile saved. Reconnect the VPN to apply it.", "VOIDCORE", System.Windows.MessageBoxButton.OK, System.Windows.MessageBoxImage.Information);
        }
        catch (Exception ex)
        {
            System.Windows.MessageBox.Show(this, ex.Message, "Invalid routing JSON", System.Windows.MessageBoxButton.OK, System.Windows.MessageBoxImage.Warning);
        }
    }
}
