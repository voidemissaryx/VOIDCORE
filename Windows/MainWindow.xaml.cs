using System.Windows;
using VOIDCORE.Windows.VpnBackend;

namespace VOIDCORE.Windows;

public partial class MainWindow : Window
{
    private readonly XrayBackend _backend = new();

    public MainWindow()
    {
        InitializeComponent();
        ConfigEditor.Text = _backend.LoadSavedConfig();
        _backend.StatusChanged += (_, status) => Dispatcher.Invoke(() =>
        {
            DetailText.Text = status;
            if (status == "اتصال متوقف شد.")
            {
                StatusText.Text = "DISCONNECTED";
                StatusText.Foreground = System.Windows.Media.Brushes.Orange;
                DisconnectButton.IsEnabled = false;
                ConnectButton.IsEnabled = true;
            }
        });
        Closed += (_, _) => _backend.Dispose();
    }

    private async void Connect_Click(object sender, RoutedEventArgs e)
    {
        ConnectButton.IsEnabled = false;
        DetailText.Text = "Validating profile and starting Xray…";
        try
        {
            await _backend.StartAsync(ConfigEditor.Text);
            StatusText.Text = "CONNECTED";
            StatusText.Foreground = System.Windows.Media.Brushes.LightGreen;
            DisconnectButton.IsEnabled = true;
        }
        catch (Exception ex)
        {
            StatusText.Text = "DISCONNECTED";
            StatusText.Foreground = System.Windows.Media.Brushes.Orange;
            DetailText.Text = ex.Message;
        }
        finally
        {
            ConnectButton.IsEnabled = !_backend.IsRunning;
        }
    }

    private void Disconnect_Click(object sender, RoutedEventArgs e)
    {
        try
        {
            _backend.Stop();
            StatusText.Text = "DISCONNECTED";
            StatusText.Foreground = System.Windows.Media.Brushes.Orange;
            DisconnectButton.IsEnabled = false;
            ConnectButton.IsEnabled = true;
        }
        catch (Exception ex)
        {
            DetailText.Text = ex.Message;
        }
    }
}
