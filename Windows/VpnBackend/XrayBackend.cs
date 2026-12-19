using System.Diagnostics;
using System.IO;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace VOIDCORE.Windows.VpnBackend;

public sealed class XrayBackend : IDisposable
{
    private readonly string _runtimeDirectory =
        Path.Combine(AppContext.BaseDirectory, "Runtime", "xray");
    private readonly string _dataDirectory =
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "VOIDCORE");
    private readonly object _sync = new();
    private Process? _process;
    private Process? _stoppingProcess;

    public event EventHandler<string>? StatusChanged;
    public event EventHandler<int>? UnexpectedExit;
    public bool IsRunning
    {
        get { lock (_sync) return _process is { HasExited: false }; }
    }

    public string SavedConfigPath => Path.Combine(_dataDirectory, "windows-config.json");

    public string LoadSavedConfig()
    {
        try { return File.Exists(SavedConfigPath) ? File.ReadAllText(SavedConfigPath) : ""; }
        catch { return ""; }
    }

    public void SaveConfig(string json)
    {
        Directory.CreateDirectory(_dataDirectory);
        File.WriteAllText(SavedConfigPath, json);
    }

    public async Task StartAsync(string sourceConfig, Features.DnsProfile? dnsProfile = null)
    {
        if (string.IsNullOrWhiteSpace(sourceConfig))
            throw new InvalidOperationException("ابتدا کانفیگ JSON مربوط به Xray را وارد کن.");

        var executable = Path.Combine(_runtimeDirectory, "xray.exe");
        var wintun = Path.Combine(_runtimeDirectory, "wintun.dll");
        if (!File.Exists(executable) || !File.Exists(wintun))
            throw new FileNotFoundException("موتور Xray یا فایل رسمی wintun.dll پیدا نشد. بسته کامل Windows را دوباره بساز.");

        JsonObject config;
        try
        {
            config = JsonNode.Parse(sourceConfig)?.AsObject()
                ?? throw new JsonException("Root must be a JSON object.");
        }
        catch (Exception ex) when (ex is JsonException or InvalidOperationException)
        {
            throw new InvalidOperationException($"کانفیگ JSON معتبر نیست: {ex.Message}", ex);
        }

        if (config["outbounds"] is not JsonArray outbounds || outbounds.Count == 0)
            throw new InvalidOperationException("کانفیگ باید حداقل یک outbound داشته باشد.");

        var appSettings = Features.WindowsAppSettingsStore.Load();
        var inbounds = config["inbounds"] as JsonArray ?? new JsonArray();
        for (var i = inbounds.Count - 1; i >= 0; i--)
        {
            var tag = inbounds[i]?["tag"]?.GetValue<string>();
            var protocol = inbounds[i]?["protocol"]?.GetValue<string>();
            if (string.Equals(protocol, "tun", StringComparison.OrdinalIgnoreCase) ||
                tag is "voidcore-tun" or "voidcore-socks" or "voidcore-http")
                inbounds.RemoveAt(i);
        }

        if (appSettings.ProxyOnly)
        {
            inbounds.Add(new JsonObject
            {
                ["tag"] = "voidcore-socks",
                ["listen"] = "127.0.0.1",
                ["port"] = 10808,
                ["protocol"] = "socks",
                ["settings"] = new JsonObject { ["auth"] = "noauth", ["udp"] = true }
            });
            inbounds.Add(new JsonObject
            {
                ["tag"] = "voidcore-http",
                ["listen"] = "127.0.0.1",
                ["port"] = 10809,
                ["protocol"] = "http",
                ["settings"] = new JsonObject()
            });
        }
        else
        {
            inbounds.Insert(0, new JsonObject
            {
                ["tag"] = "voidcore-tun",
                ["protocol"] = "tun",
                ["settings"] = new JsonObject
                {
                    ["name"] = "VOIDCORE",
                    ["desc"] = "VOIDCORE",
                    ["mtu"] = appSettings.TunMtu,
                    ["gateway"] = new JsonArray("172.19.0.1/30"),
                    ["dns"] = new JsonArray("1.1.1.1", "1.0.0.1"),
                    ["autoSystemRoutingTable"] = new JsonArray("0.0.0.0/0"),
                    ["autoOutboundsInterface"] = "auto",
                    ["autoSystemWfpBlockLeak"] = new JsonArray("dns", "misconfigtun")
                }
            });
        }
        config["inbounds"] = inbounds;

        // User routing profile is merged into the runtime config without changing the saved source profile.
        var routingProfile = Features.RoutingProfileStore.Load();
        if (routingProfile.Count > 0)
            config["routing"] = routingProfile.DeepClone();

        if (appSettings.ProxyOnly)
        {
            var proxyOutbound = outbounds
                .Select(node => new
                {
                    Protocol = node?["protocol"]?.GetValue<string>(),
                    Tag = node?["tag"]?.GetValue<string>()
                })
                .FirstOrDefault(item =>
                    !string.IsNullOrWhiteSpace(item.Tag) &&
                    item.Protocol is not ("freedom" or "blackhole" or "dns"));
            if (proxyOutbound?.Tag is not string proxyTag)
                throw new InvalidOperationException("Proxy Only mode requires a tagged proxy outbound in the Xray profile.");

            var routing = config["routing"] as JsonObject;
            if (routing is null)
            {
                routing = new JsonObject();
                config["routing"] = routing;
            }
            var proxyRule = new JsonObject
            {
                ["type"] = "field",
                ["inboundTag"] = new JsonArray("voidcore-socks", "voidcore-http"),
                ["outboundTag"] = proxyTag
            };
            if (routing["rules"] is JsonArray rules)
                rules.Insert(0, proxyRule);
            else
                routing["rules"] = new JsonArray(proxyRule);
        }

        // Keep the Android DNS profile model on Windows: Xray resolves through the
        // selected upstreams while the TUN interface keeps a local DNS interception IP.
        dnsProfile ??= Features.DnsProfile.Default;
        var dnsServers = dnsProfile.Servers
            .Where(server => !string.IsNullOrWhiteSpace(server))
            .Select(server => dnsProfile.Type switch
            {
                "DoQ" when !server.StartsWith("quic://", StringComparison.OrdinalIgnoreCase) => $"quic://{server}",
                "TCP" when !server.StartsWith("tcp://", StringComparison.OrdinalIgnoreCase) => $"tcp://{server}",
                _ => server
            })
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToArray();
        if (dnsServers.Length > 0)
        {
            var dnsConfig = config["dns"] as JsonObject;
            if (dnsConfig is null)
            {
                dnsConfig = new JsonObject();
                config["dns"] = dnsConfig;
            }
            dnsConfig["servers"] = new JsonArray(
                dnsServers.Select(server => (JsonNode?)JsonValue.Create(server)).ToArray());
            dnsConfig["queryStrategy"] = "UseIP";
        }

        Directory.CreateDirectory(_dataDirectory);
        var logDirectory = Path.Combine(_dataDirectory, "logs");
        Directory.CreateDirectory(logDirectory);
        var log = config["log"] as JsonObject ?? new JsonObject();
        log["loglevel"] ??= "warning";
        log["error"] = Path.Combine(logDirectory, "xray-error.log");
        log["access"] = Path.Combine(logDirectory, "xray-access.log");
        config["log"] = log;

        SaveConfig(sourceConfig);
        var effectiveConfigPath = Path.Combine(_dataDirectory, "runtime-config.json");
        await File.WriteAllTextAsync(effectiveConfigPath,
            config.ToJsonString(new JsonSerializerOptions { WriteIndented = true }));

        lock (_sync)
        {
            if (_process is { HasExited: false })
                throw new InvalidOperationException("VPN is already running.");
        }

        var startInfo = new ProcessStartInfo
        {
            FileName = executable,
            Arguments = $"run -c \"{effectiveConfigPath}\"",
            WorkingDirectory = _runtimeDirectory,
            UseShellExecute = true,
            Verb = "runas",
            WindowStyle = ProcessWindowStyle.Hidden
        };

        StatusChanged?.Invoke(this, "در حال درخواست دسترسی و راه‌اندازی تونل…");
        Process process;
        try
        {
            process = Process.Start(startInfo)
                ?? throw new InvalidOperationException("Windows could not start Xray.");
        }
        catch (System.ComponentModel.Win32Exception ex) when (ex.NativeErrorCode == 1223)
        {
            throw new InvalidOperationException("درخواست دسترسی Administrator لغو شد؛ برای ایجاد آداپتور VPN باید اجازه بدهی.", ex);
        }

        lock (_sync) _process = process;
        process.EnableRaisingEvents = true;
        process.Exited += (_, _) =>
        {
            bool intentionalStop;
            int exitCode;
            try { exitCode = process.ExitCode; } catch { exitCode = -1; }
            lock (_sync)
            {
                intentionalStop = ReferenceEquals(_stoppingProcess, process);
                if (intentionalStop) _stoppingProcess = null;
                if (ReferenceEquals(_process, process))
                    _process = null;
            }
            StatusChanged?.Invoke(this, "اتصال متوقف شد.");
            if (!intentionalStop)
                UnexpectedExit?.Invoke(this, exitCode);
        };

        await Task.Delay(1800);
        if (process.HasExited)
        {
            var code = process.ExitCode;
            lock (_sync) if (ReferenceEquals(_process, process)) _process = null;
            throw new InvalidOperationException($"Xray بلافاصله متوقف شد (Exit code: {code}). گزارش خطا: {Path.Combine(_dataDirectory, "logs", "xray-error.log")}");
        }
        StatusChanged?.Invoke(this, "Xray اجرا شد؛ در حال بررسی وضعیت تونل…");
    }

    public void Stop()
    {
        Process? process;
        lock (_sync)
        {
            process = _process;
            if (process is not null) _stoppingProcess = process;
        }
        if (process is null) return;

        try
        {
            if (!process.HasExited)
                process.Kill(entireProcessTree: true);
            process.WaitForExit(5000);
        }
        finally
        {
            lock (_sync)
            {
                if (ReferenceEquals(_process, process))
                    _process = null;
            }
            process.Dispose();
        }
        StatusChanged?.Invoke(this, "درخواست قطع اتصال ارسال شد.");
    }

    public void Dispose() => Stop();
}
