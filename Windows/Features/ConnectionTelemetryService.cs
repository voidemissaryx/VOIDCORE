using System.Net.NetworkInformation;
using System.Net;
using System.Net.NetworkInformation;

namespace VOIDCORE.Windows.Features;

public sealed record ConnectionTelemetrySnapshot(
    long? PingMilliseconds,
    double PacketLossPercent,
    double? JitterMilliseconds,
    double DownloadBytesPerSecond,
    double UploadBytesPerSecond,
    string Quality,
    bool AdapterAvailable);

public sealed class ConnectionTelemetryService
{
    private readonly Queue<long?> _pingSamples = new();
    private long? _lastReceived;
    private long? _lastSent;
    private DateTime _lastCounterTime;

    public async Task<ConnectionTelemetrySnapshot> SampleAsync(bool proxyOnly, CancellationToken cancellationToken = default)
    {
        long? pingMs = null;
        if (!proxyOnly)
        {
            try
            {
                using var ping = new Ping();
                var reply = await ping.SendPingAsync(IPAddress.Parse("1.1.1.1"), 1200);
                if (reply.Status == IPStatus.Success)
                    pingMs = reply.RoundtripTime;
            }
            catch (PingException) { }
            catch (InvalidOperationException) { }
        }

        _pingSamples.Enqueue(pingMs);
        while (_pingSamples.Count > 5) _pingSamples.Dequeue();

        var attempts = _pingSamples.Count;
        var failures = _pingSamples.Count(value => value is null);
        var loss = attempts == 0 ? 0 : failures * 100d / attempts;
        var successfulPings = _pingSamples.Where(value => value.HasValue).Select(value => value!.Value).ToArray();
        double? jitter = successfulPings.Length < 2
            ? null
            : successfulPings.Zip(successfulPings.Skip(1), (left, right) => Math.Abs(right - left)).Average();

        NetworkInterface? adapter = null;
        if (!proxyOnly)
        {
            adapter = NetworkInterface.GetAllNetworkInterfaces()
                .FirstOrDefault(item =>
                    item.OperationalStatus == OperationalStatus.Up &&
                    (item.Name.Contains("VOIDCORE", StringComparison.OrdinalIgnoreCase) ||
                     item.Description.Contains("VOIDCORE", StringComparison.OrdinalIgnoreCase)));
        }

        double downloadRate = 0;
        double uploadRate = 0;
        var adapterAvailable = adapter is not null;
        if (adapter is not null)
        {
            try
            {
                var stats = adapter.GetIPv4Statistics();
                var received = stats.BytesReceived;
                var sent = stats.BytesSent;
                var now = DateTime.UtcNow;
                if (_lastReceived.HasValue && _lastSent.HasValue && _lastCounterTime != default)
                {
                    var seconds = Math.Max(0.1, (now - _lastCounterTime).TotalSeconds);
                    downloadRate = Math.Max(0, received - _lastReceived.Value) / seconds;
                    uploadRate = Math.Max(0, sent - _lastSent.Value) / seconds;
                }
                _lastReceived = received;
                _lastSent = sent;
                _lastCounterTime = now;
            }
            catch (NetworkInformationException)
            {
                adapterAvailable = false;
            }
        }
        else
        {
            _lastReceived = null;
            _lastSent = null;
            _lastCounterTime = default;
        }

        var quality = proxyOnly ? "Proxy Only" :
            pingMs is null ? "No ICMP reply" :
            loss > 5 || pingMs > 180 ? "Unstable" :
            loss > 1 || pingMs > 90 ? "Moderate" : "Stable";

        return new ConnectionTelemetrySnapshot(pingMs, loss, jitter, downloadRate, uploadRate, quality, adapterAvailable);
    }

    public void Reset()
    {
        _pingSamples.Clear();
        _lastReceived = null;
        _lastSent = null;
        _lastCounterTime = default;
    }
}
