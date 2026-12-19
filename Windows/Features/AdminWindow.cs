using System.Net;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;
using VOIDCORE.Windows.Auth;

namespace VOIDCORE.Windows.Features;

public sealed class AdminWindow : Window
{
    private static readonly Brush Bg = Brush("#0D0B14");
    private static readonly Brush Panel = Brush("#171321");
    private static readonly Brush Accent = Brush("#9B5CFF");
    private static readonly Brush Muted = Brush("#A49AAF");
    private readonly SharedPresenceClient _api;
    private readonly TabControl _tabs = new();
    private readonly TabItem _servicesTab = new() { Header = "  Services  " };
    private readonly TabItem _dnsTab = new() { Header = "  DNS  " };
    private readonly TabItem _accountsTab = new() { Header = "  Accounts  " };
    private readonly TextBlock _status = new();
    private readonly StackPanel _services = new();
    private readonly StackPanel _dns = new();
    private readonly StackPanel _accounts = new();
    private readonly TextBox _notice = new();
    private readonly CheckBox _enabled = new() { Content = "Enable VPN service" };
    private readonly CheckBox _maintenance = new() { Content = "Maintenance mode" };
    private readonly CheckBox _forceUpdate = new() { Content = "Force update" };
    private bool _busy;

    public AdminWindow(SharedPresenceClient api)
    {
        _api = api;
        Title = "VOIDCORE · Admin Center";
        Width = 1120; Height = 780; MinWidth = 900; MinHeight = 620;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        Background = Bg; Foreground = Brushes.White;
        BuildUi();
        Loaded += async (_, _) => await RefreshAllAsync();
    }

    private static SolidColorBrush Brush(string value) => new((Color)ColorConverter.ConvertFromString(value)!);

    private void BuildUi()
    {
        var root = new Grid { Margin = new Thickness(24) };
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        var header = new DockPanel { Margin = new Thickness(0, 0, 0, 18) };
        var titleStack = new StackPanel();
        titleStack.Children.Add(new TextBlock { Text = "ADMIN CENTER", FontSize = 11, FontWeight = FontWeights.Bold, Foreground = Brush("#C7A5FF") });
        titleStack.Children.Add(new TextBlock { Text = "Manage your VOIDCORE network", FontSize = 25, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 5, 0, 0) });
        DockPanel.SetDock(titleStack, Dock.Left); header.Children.Add(titleStack);
        var refresh = ActionButton("↻  Refresh", false);
        refresh.Click += async (_, _) => await RefreshAllAsync();
        DockPanel.SetDock(refresh, Dock.Right); header.Children.Add(refresh);
        root.Children.Add(header);

        _tabs.Background = Panel;
        _tabs.BorderBrush = Brush("#30263F");
        _tabs.SelectionChanged += (_, _) =>
        {
            if (_tabs.SelectedContent is FrameworkElement element)
            {
                element.Opacity = 0;
                var animation = new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(180));
                element.BeginAnimation(OpacityProperty, animation);
            }
        };
        _servicesTab.Content = BuildServicesTab();
        _dnsTab.Content = BuildDnsTab();
        _accountsTab.Content = BuildAccountsTab();
        Grid.SetRow(_tabs, 1); root.Children.Add(_tabs);

        _status.Foreground = Muted;
        _status.FontSize = 11;
        _status.Margin = new Thickness(2, 12, 0, 0);
        Grid.SetRow(_status, 2); root.Children.Add(_status);
        Content = root;
    }

    private UIElement BuildServicesTab()
    {
        var panel = new StackPanel { Margin = new Thickness(20) };
        panel.Children.Add(SectionTitle("VPN SERVICE CONTROL", "Control service availability and maintenance notices."));
        panel.Children.Add(Card(_services));
        _services.Children.Add(CheckRow(_enabled, "Allow users to start new VPN connections."));
        _services.Children.Add(CheckRow(_forceUpdate, "Require users to install the latest release."));
        _services.Children.Add(CheckRow(_maintenance, "Temporarily block new connections and show maintenance status."));
        var noticeLabel = new TextBlock { Text = "USER NOTICE", Foreground = Brush("#C7A5FF"), FontWeight = FontWeights.Bold, Margin = new Thickness(0, 20, 0, 8) };
        panel.Children.Add(noticeLabel);
        _notice.AcceptsReturn = true; _notice.TextWrapping = TextWrapping.Wrap;
        _notice.MinHeight = 100; _notice.MaxLength = 500;
        StyleInput(_notice);
        panel.Children.Add(_notice);
        var save = ActionButton("Save service settings", true);
        save.Margin = new Thickness(0, 16, 0, 0);
        save.Click += async (_, _) => await SaveServicesAsync();
        panel.Children.Add(save);
        return new ScrollViewer { Content = panel, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
    }

    private UIElement BuildDnsTab()
    {
        var panel = new DockPanel { Margin = new Thickness(20) };
        var top = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 14) };
        top.Children.Add(SectionTitle("DNS CATALOG", "Publish DNS providers to Android and Windows DNS menus."));
        var add = ActionButton("+  Add provider", true);
        add.Margin = new Thickness(18, 0, 0, 0);
        add.Click += async (_, _) => await EditDnsAsync(null);
        top.Children.Add(add); DockPanel.SetDock(top, Dock.Top); panel.Children.Add(top);
        var scroll = new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Content = _dns };
        panel.Children.Add(scroll);
        return panel;
    }

    private UIElement BuildAccountsTab()
    {
        var panel = new DockPanel { Margin = new Thickness(20) };
        var top = SectionTitle("ACCOUNT DIRECTORY", "Review account status and administer user access.");
        DockPanel.SetDock(top, Dock.Top); panel.Children.Add(top);
        panel.Children.Add(new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Content = _accounts });
        return panel;
    }

    private static UIElement SectionTitle(string title, string subtitle)
    {
        var stack = new StackPanel { Margin = new Thickness(0, 0, 0, 16) };
        stack.Children.Add(new TextBlock { Text = title, FontSize = 12, FontWeight = FontWeights.Bold, Foreground = Brush("#C7A5FF") });
        stack.Children.Add(new TextBlock { Text = subtitle, FontSize = 12, Foreground = Muted, Margin = new Thickness(0, 5, 0, 0) });
        return stack;
    }

    private static Border Card(UIElement child) => new()
    {
        Background = Panel, BorderBrush = Brush("#30263F"), BorderThickness = new Thickness(1),
        CornerRadius = new CornerRadius(15), Padding = new Thickness(18), Child = child
    };

    private static UIElement CheckRow(CheckBox check, string description)
    {
        var row = new StackPanel { Margin = new Thickness(0, 8, 0, 8) };
        check.Foreground = Brushes.White; check.FontWeight = FontWeights.SemiBold;
        row.Children.Add(check);
        row.Children.Add(new TextBlock { Text = description, Foreground = Muted, FontSize = 11, Margin = new Thickness(24, 3, 0, 0) });
        return row;
    }

    private static void StyleInput(Control control)
    {
        control.Foreground = Brushes.White; control.Background = Brush("#100D18");
        control.BorderBrush = Brush("#49365F"); control.BorderThickness = new Thickness(1);
        control.Padding = new Thickness(10);
    }

    private static Button ActionButton(string label, bool primary)
    {
        var button = new Button
        {
            Content = label, Padding = new Thickness(16, 10, 16, 10), Cursor = System.Windows.Input.Cursors.Hand,
            Foreground = Brushes.White, Background = primary ? Accent : Brush("#292238"),
            BorderBrush = primary ? Accent : Brush("#49365F"), BorderThickness = new Thickness(1),
            FontWeight = FontWeights.SemiBold
        };
        var normal = button.Background;
        button.MouseEnter += (_, _) =>
        {
            button.Background = Brush("#B17BFF");
            button.RenderTransform = new TranslateTransform(0, -1);
            button.BeginAnimation(OpacityProperty, new DoubleAnimation(1, .88, TimeSpan.FromMilliseconds(90)));
        };
        button.MouseLeave += (_, _) =>
        {
            button.Background = normal;
            button.RenderTransform = new TranslateTransform(0, 0);
            button.BeginAnimation(OpacityProperty, new DoubleAnimation(.88, 1, TimeSpan.FromMilliseconds(100)));
        };
        return button;
    }

    private async Task RefreshAllAsync()
    {
        if (_busy) return;
        _busy = true; SetStatus("Refreshing admin data…");
        try
        {
            var access = await _api.AdminRequestAsync("admin-users", new { action = "my-access" });
            var permissions = access.TryGetProperty("permissions", out var p) ? p : default;
            bool Can(string key) => permissions.ValueKind == JsonValueKind.Object &&
                ((permissions.TryGetProperty("full_access", out var full) && full.ValueKind == JsonValueKind.True) ||
                 (permissions.TryGetProperty(key, out var value) && value.ValueKind == JsonValueKind.True));
            if (!Can("show_admin_panel")) throw new UnauthorizedAccessException("Your account does not have permission to open the admin panel.");
            _tabs.Items.Clear();
            var tasks = new List<Task>();
            if (Can("manage_services")) { _tabs.Items.Add(_servicesTab); tasks.Add(LoadServicesAsync()); }
            if (Can("manage_dns")) { _tabs.Items.Add(_dnsTab); tasks.Add(LoadDnsAsync()); }
            if (Can("manage_accounts")) { _tabs.Items.Add(_accountsTab); tasks.Add(LoadAccountsAsync()); }
            await Task.WhenAll(tasks);
            SetStatus(_tabs.Items.Count == 0
                ? "No admin sections have been assigned to your account."
                : "Admin data updated · " + DateTime.Now.ToString("HH:mm:ss"));
        }
        catch (Exception ex) { SetStatus(ex.Message, true); }
        finally { _busy = false; }
    }

    private async Task LoadServicesAsync()
    {
        var data = await _api.AdminRequestAsync("admin-services", new { action = "get" });
        var service = data.TryGetProperty("service", out var s) ? s : default;
        _enabled.IsChecked = !service.TryGetProperty("enabled", out var enabled) || enabled.ValueKind != JsonValueKind.False;
        _maintenance.IsChecked = service.TryGetProperty("maintenance", out var maintenance) && maintenance.ValueKind == JsonValueKind.True;
        _forceUpdate.IsChecked = !service.TryGetProperty("force_update_enabled", out var force) || force.ValueKind != JsonValueKind.False;
        _notice.Text = service.TryGetProperty("message", out var message) ? message.GetString() ?? "" : "";
    }

    private async Task SaveServicesAsync()
    {
        try
        {
            SetStatus("Saving service settings…");
            await _api.AdminRequestAsync("admin-services", new
            {
                action = "update", enabled = _enabled.IsChecked == true,
                maintenance = _maintenance.IsChecked == true,
                force_update_enabled = _forceUpdate.IsChecked == true,
                message = _notice.Text.Trim()
            });
            SetStatus("Service settings saved.");
        }
        catch (Exception ex) { SetStatus(ex.Message, true); }
    }

    private async Task LoadDnsAsync()
    {
        var data = await _api.AdminRequestAsync("dns-catalog", new { action = "admin-get" });
        _dns.Children.Clear();
        if (!data.TryGetProperty("providers", out var providers) || providers.ValueKind != JsonValueKind.Array) return;
        foreach (var provider in providers.EnumerateArray())
        {
            var item = provider.Clone();
            var row = new DockPanel { Margin = new Thickness(0, 0, 0, 10), LastChildFill = true };
            var actions = new StackPanel { Orientation = Orientation.Horizontal };
            var edit = ActionButton("Edit", false);
            edit.Margin = new Thickness(5, 0, 0, 0);
            edit.Click += async (_, _) => await EditDnsAsync(item);
            var delete = ActionButton("Delete", false);
            delete.Margin = new Thickness(5, 0, 0, 0);
            delete.Click += async (_, _) => await DeleteDnsAsync(item);
            actions.Children.Add(edit); actions.Children.Add(delete);
            DockPanel.SetDock(actions, Dock.Right); row.Children.Add(actions);
            var text = new StackPanel();
            var name = item.TryGetProperty("name", out var n) ? n.GetString() : "DNS provider";
            var ips = item.TryGetProperty("ips", out var ip) && ip.ValueKind == JsonValueKind.Array
                ? string.Join(" · ", ip.EnumerateArray().Select(v => v.ToString())) : "";
            text.Children.Add(new TextBlock { Text = name ?? "DNS provider", FontWeight = FontWeights.Bold, Foreground = Brushes.White });
            text.Children.Add(new TextBlock { Text = ips, Foreground = Muted, FontSize = 11, Margin = new Thickness(0, 4, 0, 0) });
            row.Children.Add(Card(text)); _dns.Children.Add(row);
        }
    }

    private async Task EditDnsAsync(JsonElement? existing)
    {
        string ExistingText(string key, string fallback = "") =>
            existing is JsonElement item && item.TryGetProperty(key, out var value) ? value.ToString() : fallback;
        bool ExistingFlag(string key, bool fallback) =>
            existing is JsonElement item && item.TryGetProperty(key, out var value)
                ? value.ValueKind == JsonValueKind.True : fallback;
        var name = InputDialog("DNS provider name", ExistingText("name"));
        if (name is null) return;
        var description = InputDialog("Description", ExistingText("description"));
        if (description is null) return;
        var primary = InputDialog("Primary DNS IP", ReadIp(existing, 0) ?? "1.1.1.1");
        if (primary is null) return;
        var secondary = InputDialog("Secondary DNS IP (optional)", ReadIp(existing, 1) ?? "1.0.0.1");
        if (secondary is null) return;
        var host = InputDialog("DNS hostname (optional)", ExistingText("host", primary));
        if (host is null) return;
        if (!IPAddress.TryParse(primary, out _) || (!string.IsNullOrWhiteSpace(secondary) && !IPAddress.TryParse(secondary, out _)))
        { SetStatus("Enter valid DNS IP addresses.", true); return; }
        var id = existing?.TryGetProperty("id", out var idValue) == true
            ? idValue.GetString() ?? Slug(name) : Slug(name);
        try
        {
            await _api.AdminRequestAsync("dns-catalog", new
            {
                action = "upsert",
                provider = new { id, name, description, host = string.IsNullOrWhiteSpace(host) ? primary : host,
                    path = ExistingText("path", "/dns-query"),
                    ips = new[] { primary, secondary }.Where(v => !string.IsNullOrWhiteSpace(v)).ToArray(),
                    bootstraps = new[] { primary, secondary }.Where(v => !string.IsNullOrWhiteSpace(v)).ToArray(),
                    udp = ExistingFlag("udp", true), tcp = ExistingFlag("tcp", true),
                    doh = ExistingFlag("doh", false), doq = ExistingFlag("doq", false),
                    display_order = existing?.TryGetProperty("display_order", out var order) == true && order.TryGetInt32(out var parsedOrder) ? parsedOrder : 100 }
            });
            await LoadDnsAsync(); SetStatus("DNS provider saved.");
        }
        catch (Exception ex) { SetStatus(ex.Message, true); }
    }

    private async Task DeleteDnsAsync(JsonElement provider)
    {
        var id = provider.TryGetProperty("id", out var value) ? value.GetString() : null;
        var name = provider.TryGetProperty("name", out var n) ? n.GetString() : "this provider";
        if (id is null || MessageBox.Show($"Delete {name} from the shared DNS catalog?", "VOIDCORE Admin", MessageBoxButton.YesNo, MessageBoxImage.Warning) != MessageBoxResult.Yes) return;
        try { await _api.AdminRequestAsync("dns-catalog", new { action = "delete", id }); await LoadDnsAsync(); SetStatus("DNS provider deleted."); }
        catch (Exception ex) { SetStatus(ex.Message, true); }
    }

    private async Task LoadAccountsAsync()
    {
        var data = await _api.AdminRequestAsync("admin-users", new { action = "list" });
        _accounts.Children.Clear();
        if (!data.TryGetProperty("users", out var users) || users.ValueKind != JsonValueKind.Array) return;
        foreach (var user in users.EnumerateArray())
        {
            var item = user.Clone();
            var id = item.TryGetProperty("id", out var uid) ? uid.GetString() : null;
            var username = item.TryGetProperty("username", out var un) ? un.GetString() : "Unknown";
            var email = item.TryGetProperty("email", out var em) ? em.GetString() : "";
            var disabled = item.TryGetProperty("disabled", out var dis) && dis.ValueKind == JsonValueKind.True;
            var online = item.TryGetProperty("online", out var on) && on.ValueKind == JsonValueKind.True;
            var row = new DockPanel { Margin = new Thickness(0, 0, 0, 9) };
            var actions = new StackPanel { Orientation = Orientation.Horizontal };
            var toggle = ActionButton(disabled ? "Enable" : "Disable", !disabled);
            toggle.Margin = new Thickness(5, 0, 0, 0);
            toggle.Click += async (_, _) => await SetAccountStateAsync(id, disabled);
            actions.Children.Add(toggle);
            var edit = ActionButton("Edit", false); edit.Margin = new Thickness(5, 0, 0, 0);
            edit.Click += async (_, _) => await EditAccountAsync(item);
            actions.Children.Add(edit);
            var access = ActionButton("Access", false); access.Margin = new Thickness(5, 0, 0, 0);
            access.Click += async (_, _) => await EditAccessAsync(item);
            actions.Children.Add(access);
            var delete = ActionButton("Delete", false); delete.Margin = new Thickness(5, 0, 0, 0);
            delete.Click += async (_, _) => await DeleteAccountAsync(id, username);
            actions.Children.Add(delete);
            DockPanel.SetDock(actions, Dock.Right); row.Children.Add(actions);
            var details = new StackPanel();
            details.Children.Add(new TextBlock { Text = username ?? "Unknown", Foreground = Brushes.White, FontWeight = FontWeights.Bold });
            details.Children.Add(new TextBlock { Text = $"{email}   ·   {(online ? "ONLINE" : disabled ? "DISABLED" : "OFFLINE")}", Foreground = online ? Brush("#79D99A") : Muted, FontSize = 11, Margin = new Thickness(0, 4, 0, 0) });
            if (item.TryGetProperty("tag", out var tag) && tag.ValueKind == JsonValueKind.Object &&
                tag.TryGetProperty("name", out var tagName) && !string.IsNullOrWhiteSpace(tagName.GetString()))
            {
                var colorText = tag.TryGetProperty("color", out var tagColor) ? tagColor.GetString() : "#9B72F2";
                var colorBrush = System.Text.RegularExpressions.Regex.IsMatch(colorText ?? "", "^#[0-9A-Fa-f]{6}$")
                    ? Brush(colorText!) : Brush("#9B72F2");
                details.Children.Add(new TextBlock { Text = tagName.GetString()!.ToUpperInvariant(), Foreground = colorBrush, FontSize = 10, FontWeight = FontWeights.Bold, Margin = new Thickness(0, 5, 0, 0) });
            }
            row.Children.Add(Card(details)); _accounts.Children.Add(row);
        }
    }

    private async Task SetAccountStateAsync(string? id, bool currentlyDisabled)
    {
        if (string.IsNullOrWhiteSpace(id)) return;
        var action = currentlyDisabled ? "enable" : "disable";
        if (!currentlyDisabled && MessageBox.Show("Disable this VOIDCORE account?", "VOIDCORE Admin", MessageBoxButton.YesNo, MessageBoxImage.Warning) != MessageBoxResult.Yes) return;
        try { await _api.AdminRequestAsync("admin-users", new { action, userId = id }); await LoadAccountsAsync(); SetStatus("Account status updated."); }
        catch (Exception ex) { SetStatus(ex.Message, true); }
    }

    private async Task EditAccountAsync(JsonElement user)
    {
        var id = user.TryGetProperty("id", out var uid) ? uid.GetString() : null;
        if (id is null) return;
        var username = InputDialog("Username", user.TryGetProperty("username", out var un) ? un.GetString() ?? "" : "");
        if (username is null) return;
        var email = InputDialog("Email address", user.TryGetProperty("email", out var em) ? em.GetString() ?? "" : "");
        if (email is null) return;
        var password = InputDialog("New password (leave blank to keep current)", "");
        if (password is null) return;
        if (password.Length > 0 && password.Length < 8) { SetStatus("Password must contain at least 8 characters.", true); return; }
        try
        {
            await _api.AdminRequestAsync("admin-users", new
            {
                action = "update", userId = id, username, email,
                password = string.IsNullOrWhiteSpace(password) ? null : password
            });
            await LoadAccountsAsync(); SetStatus("Account updated. Email changes may require confirmation.");
        }
        catch (Exception ex) { SetStatus(ex.Message, true); }
    }

    private async Task DeleteAccountAsync(string? id, string? username)
    {
        if (string.IsNullOrWhiteSpace(id) ||
            MessageBox.Show($"Permanently delete {username ?? "this account"} and its authentication account?",
                "Delete VOIDCORE account", MessageBoxButton.YesNo, MessageBoxImage.Warning) != MessageBoxResult.Yes) return;
        try
        {
            await _api.AdminRequestAsync("admin-users", new { action = "delete", userId = id });
            await LoadAccountsAsync(); SetStatus("Account deleted.");
        }
        catch (Exception ex) { SetStatus(ex.Message, true); }
    }

    private async Task EditAccessAsync(JsonElement user)
    {
        var id = user.TryGetProperty("id", out var uid) ? uid.GetString() : null;
        if (id is null) return;
        var own = await _api.AdminRequestAsync("admin-users", new { action = "my-access" });
        var ownPermissions = own.TryGetProperty("permissions", out var op) ? op : default;
        var canGrant = ownPermissions.ValueKind == JsonValueKind.Object &&
            ownPermissions.TryGetProperty("full_access", out var ownFull) && ownFull.ValueKind == JsonValueKind.True;

        var current = user.TryGetProperty("permissions", out var p) ? p : default;
        bool Read(string key) => current.ValueKind == JsonValueKind.Object &&
            current.TryGetProperty(key, out var v) && v.ValueKind == JsonValueKind.True;
        var tag = user.TryGetProperty("tag", out var tagValue) && tagValue.ValueKind == JsonValueKind.Object ? tagValue : default;
        var tagName = new TextBox { Text = tag.ValueKind == JsonValueKind.Object && tag.TryGetProperty("name", out var tn) ? tn.GetString() ?? "" : "", Margin = new Thickness(0, 4, 0, 10) };
        var tagColor = new TextBox { Text = tag.ValueKind == JsonValueKind.Object && tag.TryGetProperty("color", out var tc) ? tc.GetString() ?? "#9B72F2" : "#9B72F2", Margin = new Thickness(0, 4, 0, 10) };
        StyleInput(tagName); StyleInput(tagColor);
        var stack = new StackPanel { Margin = new Thickness(14) };
        stack.Children.Add(new TextBlock { Text = "ACCOUNT TAG", Foreground = Brush("#C7A5FF"), FontWeight = FontWeights.Bold });
        stack.Children.Add(new TextBlock { Text = "Tag name", Foreground = Muted, FontSize = 11 }); stack.Children.Add(tagName);
        stack.Children.Add(new TextBlock { Text = "Tag color (HEX)", Foreground = Muted, FontSize = 11 }); stack.Children.Add(tagColor);

        var boxes = new Dictionary<string, CheckBox>();
        if (canGrant)
        {
            stack.Children.Add(new TextBlock { Text = "ADMIN PERMISSIONS", Foreground = Brush("#C7A5FF"), FontWeight = FontWeights.Bold, Margin = new Thickness(0, 12, 0, 4) });
            foreach (var (key, label) in new[] {
                ("full_access", "Full Access"), ("show_admin_panel", "Show admin panel"),
                ("manage_accounts", "Manage accounts"), ("manage_services", "Manage services"),
                ("manage_dns", "Manage DNS"), ("manage_appearance", "Manage appearance")
            })
            {
                var check = new CheckBox { Content = label, IsChecked = Read(key), Foreground = Brushes.White, Margin = new Thickness(2, 6, 2, 6) };
                boxes[key] = check; stack.Children.Add(check);
            }
            boxes["full_access"].Checked += (_, _) => { foreach (var pair in boxes.Where(x => x.Key != "full_access")) pair.Value.IsChecked = true; };
            boxes["full_access"].Unchecked += (_, _) => { foreach (var pair in boxes.Where(x => x.Key != "full_access")) pair.Value.IsChecked = false; };
        }
        else
        {
            stack.Children.Add(new TextBlock { Text = "Only a Full Access administrator can change permissions. You can still update this account tag.", Foreground = Muted, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 10, 0, 0) });
        }

        var dialog = new Window { Title = "Manage account", Owner = this, Width = 420, Height = canGrant ? 560 : 300, MinHeight = 280, WindowStartupLocation = WindowStartupLocation.CenterOwner, Background = Bg, Content = new ScrollViewer { Content = stack, VerticalScrollBarVisibility = ScrollBarVisibility.Auto } };
        var save = ActionButton("Save changes", true); save.Margin = new Thickness(0, 12, 0, 0);
        save.Click += (_, _) => dialog.DialogResult = true; stack.Children.Add(save);
        if (dialog.ShowDialog() != true) return;
        var color = tagColor.Text.Trim();
        if (!System.Text.RegularExpressions.Regex.IsMatch(color, "^#[0-9A-Fa-f]{6}$"))
        { SetStatus("Tag color must use #RRGGBB format.", true); return; }
        var name = tagName.Text.Trim();
        try
        {
            if (canGrant)
            {
                await _api.AdminRequestAsync("admin-users", new {
                    action = "set-access", userId = id,
                    tagName = name.Length == 0 ? null : name,
                    tagColor = name.Length == 0 ? null : color.ToUpperInvariant(),
                    permissions = boxes.ToDictionary(x => x.Key, x => x.Value.IsChecked == true)
                });
            }
            else
            {
                await _api.AdminRequestAsync("admin-users", new {
                    action = "set-tag", userId = id,
                    tagName = name.Length == 0 ? null : name,
                    tagColor = name.Length == 0 ? null : color.ToUpperInvariant()
                });
            }
            await LoadAccountsAsync(); SetStatus("Account tag and permissions saved.");
        }
        catch (Exception ex) { SetStatus(ex.Message, true); }
    }

    private static string? ReadIp(JsonElement? provider, int index)
    {
        if (provider is not JsonElement item || !item.TryGetProperty("ips", out var ips) || ips.ValueKind != JsonValueKind.Array || ips.GetArrayLength() <= index) return null;
        return ips[index].GetString();
    }

    private static string Slug(string value) => System.Text.RegularExpressions.Regex.Replace(value.ToLowerInvariant(), "[^a-z0-9_-]+", "-").Trim('-');

    private string? InputDialog(string title, string initial)
    {
        var box = new TextBox { Text = initial, Margin = new Thickness(14), Padding = new Thickness(9), Background = Brush("#100D18"), Foreground = Brushes.White, BorderBrush = Brush("#49365F") };
        var stack = new StackPanel(); stack.Children.Add(new TextBlock { Text = title, Foreground = Brushes.White, Margin = new Thickness(14, 14, 14, 0) }); stack.Children.Add(box);
        var ok = ActionButton("Save", true); ok.Margin = new Thickness(14);
        var dialog = new Window { Title = "VOIDCORE", Owner = this, Width = 390, Height = 170, WindowStartupLocation = WindowStartupLocation.CenterOwner, Background = Bg, Content = stack, ResizeMode = ResizeMode.NoResize };
        ok.Click += (_, _) => dialog.DialogResult = true; stack.Children.Add(ok);
        return dialog.ShowDialog() == true ? box.Text.Trim() : null;
    }

    private void SetStatus(string message, bool error = false)
    {
        _status.Text = message;
        _status.Foreground = error ? Brush("#FF9B9B") : Muted;
    }
}
