using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace VOIDCORE.Windows.VpnBackend;

/// <summary>
/// Converts common Android-compatible proxy share links into a single-server Xray profile.
/// Supported: VLESS, VMess, Trojan, Shadowsocks, SOCKS and HTTP.
/// </summary>
public static class ProxyLinkParser
{
    public static string ToXrayJson(string input)
    {
        var link = input.Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries)
            .Select(x => x.Trim())
            .FirstOrDefault(x => x.Contains("://", StringComparison.Ordinal))
            ?? throw new FormatException("Paste one supported proxy share link.");

        if (input.Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries).Count(x => x.Contains("://")) > 1)
            throw new FormatException("Import one proxy link at a time. Multiple profiles will be supported in a later step.");

        var schemeEnd = link.IndexOf("://", StringComparison.Ordinal);
        var scheme = link[..schemeEnd].ToLowerInvariant();
        if (scheme == "vmess") return BuildVmess(link);
        if (scheme == "ss" && !link[(schemeEnd + 3)..].Contains('@'))
        {
            var encoded = link[(schemeEnd + 3)..].Split('#')[0];
            try
            {
                var decoded = Encoding.UTF8.GetString(Convert.FromBase64String(PadBase64(encoded)));
                if (decoded.Contains('@')) return BuildLegacyShadowsocks(decoded, link);
            }
            catch (FormatException) { }
        }
        if (scheme is "vless" or "trojan" or "ss" or "socks" or "socks5" or "http")
            return BuildUriProfile(link, scheme);

        throw new FormatException($"The {scheme.ToUpperInvariant()} protocol is not yet available in the Windows Xray importer.");
    }


    private static string BuildLegacyShadowsocks(string decoded, string originalLink)
    {
        var at = decoded.LastIndexOf('@');
        var credentials = decoded[..at];
        var endpoint = decoded[(at + 1)..];
        var colon = endpoint.LastIndexOf(':');
        if (colon <= 0 || !int.TryParse(endpoint[(colon + 1)..], out var port) || port is < 1 or > 65535)
            throw new FormatException("Shadowsocks link has an invalid server or port.");
        var server = endpoint[..colon].Trim('[', ']');
        var split = credentials.IndexOf(':');
        if (split <= 0) throw new FormatException("Shadowsocks credentials are invalid.");
        var user = new JsonObject
        {
            ["method"] = credentials[..split],
            ["password"] = credentials[(split + 1)..]
        };
        var tag = originalLink.Contains('#') ? Uri.UnescapeDataString(originalLink[(originalLink.IndexOf('#') + 1)..]) : "Shadowsocks";
        return BuildConfig("shadowsocks", server, port, user, new JsonObject { ["network"] = "tcp", ["security"] = "none" }, tag);
    }

    private static string BuildVmess(string link)
    {
        var payload = link[(link.IndexOf("://", StringComparison.Ordinal) + 3)..].Trim();
        var json = Encoding.UTF8.GetString(Convert.FromBase64String(PadBase64(payload)));
        using var doc = JsonDocument.Parse(json);
        var root = doc.RootElement;
        string Get(string key, string fallback = "") =>
            root.TryGetProperty(key, out var value) ? value.ToString() : fallback;

        var server = Get("add");
        var port = ParsePort(Get("port"));
        var id = Get("id");
        if (server.Length == 0 || id.Length == 0)
            throw new FormatException("VMess link is missing its server or UUID.");

        var network = NormalizeNetwork(Get("net", "tcp"));
        var stream = BuildStream(network, Get("tls"), Get("sni", Get("host")), Get("host"), Get("path"), Get("fp"), new Dictionary<string, string>());
        var user = new JsonObject
        {
            ["id"] = id,
            ["alterId"] = int.TryParse(Get("aid", "0"), out var aid) ? aid : 0,
            ["security"] = Get("scy", "auto")
        };
        return BuildConfig("vmess", server, port, user, stream, Get("ps", "VMess"));
    }

    private static string BuildUriProfile(string link, string scheme)
    {
        if (!Uri.TryCreate(link, UriKind.Absolute, out var uri) || string.IsNullOrWhiteSpace(uri.Host))
            throw new FormatException("The proxy share link is malformed.");

        var server = uri.Host;
        var port = uri.IsDefaultPort ? (scheme == "https" ? 443 : 80) : uri.Port;
        if (port is < 1 or > 65535) throw new FormatException("The proxy port is invalid.");
        var query = ParseQuery(uri.Query);
        var fragment = Uri.UnescapeDataString(uri.Fragment.TrimStart('#'));
        var stream = BuildStream(
            NormalizeNetwork(query.GetValueOrDefault("type", "tcp")),
            query.GetValueOrDefault("security", scheme == "trojan" ? "tls" : ""),
            query.GetValueOrDefault("sni", query.GetValueOrDefault("host", "")),
            query.GetValueOrDefault("host", ""),
            query.GetValueOrDefault("path", query.GetValueOrDefault("serviceName", "")),
            query.GetValueOrDefault("fp", ""), query);

        JsonObject user;
        string protocol;
        var userInfo = Uri.UnescapeDataString(uri.UserInfo);
        switch (scheme)
        {
            case "vless":
                if (string.IsNullOrWhiteSpace(userInfo)) throw new FormatException("VLESS link is missing its UUID.");
                protocol = "vless";
                user = new JsonObject { ["id"] = userInfo, ["encryption"] = query.GetValueOrDefault("encryption", "none") };
                if (query.TryGetValue("flow", out var flow) && flow.Length > 0) user["flow"] = flow;
                break;
            case "trojan":
                if (string.IsNullOrWhiteSpace(userInfo)) throw new FormatException("Trojan link is missing its password.");
                protocol = "trojan";
                user = new JsonObject { ["password"] = userInfo };
                break;
            case "ss":
                protocol = "shadowsocks";
                var credentials = DecodeShadowsocksUserInfo(userInfo);
                user = new JsonObject { ["method"] = credentials.Method, ["password"] = credentials.Password };
                break;
            case "socks":
            case "socks5":
                protocol = "socks";
                user = new JsonObject();
                if (userInfo.Length > 0)
                {
                    var split = userInfo.Split(':', 2);
                    user["servers"] = new JsonArray(new JsonObject
                    {
                        ["address"] = server, ["port"] = port,
                        ["users"] = new JsonArray(new JsonObject
                        {
                            ["user"] = split[0], ["pass"] = split.Length > 1 ? split[1] : ""
                        })
                    });
                    return BuildConfigWithServer(protocol, server, port, user, stream, fragment);
                }
                break;
            case "http":
                protocol = "http";
                user = new JsonObject();
                if (userInfo.Length > 0)
                {
                    var split = userInfo.Split(':', 2);
                    user["servers"] = new JsonArray(new JsonObject
                    {
                        ["address"] = server, ["port"] = port,
                        ["users"] = new JsonArray(new JsonObject
                        {
                            ["user"] = split[0], ["pass"] = split.Length > 1 ? split[1] : ""
                        })
                    });
                    return BuildConfigWithServer(protocol, server, port, user, stream, fragment);
                }
                break;
            default:
                throw new FormatException("Unsupported proxy protocol.");
        }

        return BuildConfig(protocol, server, port, user, stream, fragment);
    }

    private static string BuildConfig(string protocol, string server, int port, JsonObject user, JsonObject stream, string tag)
    {
        JsonObject settings;
        if (protocol is "vless" or "vmess")
        {
            settings = new JsonObject
            {
                ["vnext"] = new JsonArray(new JsonObject
                {
                    ["address"] = server, ["port"] = port,
                    ["users"] = new JsonArray(user)
                })
            };
        }
        else if (protocol == "trojan")
        {
            settings = new JsonObject
            {
                ["servers"] = new JsonArray(new JsonObject
                {
                    ["address"] = server, ["port"] = port,
                    ["password"] = user["password"]?.DeepClone()
                })
            };
        }
        else if (protocol == "shadowsocks")
        {
            settings = new JsonObject
            {
                ["servers"] = new JsonArray(new JsonObject
                {
                    ["address"] = server, ["port"] = port,
                    ["method"] = user["method"]?.DeepClone(),
                    ["password"] = user["password"]?.DeepClone()
                })
            };
        }
        else
        {
            settings = new JsonObject
            {
                ["servers"] = new JsonArray(new JsonObject
                {
                    ["address"] = server, ["port"] = port
                })
            };
        }
        return BuildConfigWithServer(protocol, server, port, settings, stream, tag);
    }

    private static string BuildConfigWithServer(string protocol, string server, int port, JsonObject settings, JsonObject stream, string tag)
    {
        var outbound = new JsonObject
        {
            ["tag"] = "proxy",
            ["protocol"] = protocol,
            ["settings"] = settings,
            ["streamSettings"] = stream
        };
        var config = new JsonObject
        {
            ["log"] = new JsonObject { ["loglevel"] = "warning" },
            ["outbounds"] = new JsonArray(
                outbound,
                new JsonObject { ["tag"] = "direct", ["protocol"] = "freedom", ["settings"] = new JsonObject() },
                new JsonObject { ["tag"] = "block", ["protocol"] = "blackhole", ["settings"] = new JsonObject() }),
            ["routing"] = new JsonObject
            {
                ["domainStrategy"] = "IPIfNonMatch",
                ["rules"] = new JsonArray(new JsonObject
                {
                    ["type"] = "field", ["inboundTag"] = new JsonArray("voidcore-tun"), ["outboundTag"] = "proxy"
                })
            }
        };
        return config.ToJsonString(new JsonSerializerOptions { WriteIndented = true });
    }

    private static JsonObject BuildStream(string network, string security, string sni, string host, string path, string fingerprint, IReadOnlyDictionary<string, string> query)
    {
        var stream = new JsonObject { ["network"] = network, ["security"] = "none" };
        if (security.Equals("tls", StringComparison.OrdinalIgnoreCase))
        {
            stream["security"] = "tls";
            stream["tlsSettings"] = new JsonObject
            {
                ["serverName"] = sni,
                ["alpn"] = new JsonArray("h2", "http/1.1"),
                ["fingerprint"] = fingerprint.Length > 0 ? fingerprint : "chrome"
            };
        }
        else if (security.Equals("reality", StringComparison.OrdinalIgnoreCase))
        {
            var publicKey = query.GetValueOrDefault("pbk", query.GetValueOrDefault("publicKey", ""));
            var shortId = query.GetValueOrDefault("sid", query.GetValueOrDefault("shortId", ""));
            if (publicKey.Length == 0)
                throw new FormatException("Reality link is missing its public key (pbk).");
            stream["security"] = "reality";
            stream["realitySettings"] = new JsonObject
            {
                ["serverName"] = sni,
                ["fingerprint"] = fingerprint.Length > 0 ? fingerprint : "chrome",
                ["publicKey"] = publicKey,
                ["shortId"] = shortId,
                ["spiderX"] = query.GetValueOrDefault("spx", "/")
            };
        }

        if (network == "ws")
            stream["wsSettings"] = new JsonObject
            {
                ["path"] = path.Length > 0 ? path : "/",
                ["headers"] = new JsonObject { ["Host"] = host }
            };
        else if (network == "grpc")
            stream["grpcSettings"] = new JsonObject { ["serviceName"] = path };
        else if (network == "http")
            stream["httpSettings"] = new JsonObject
            {
                ["path"] = path.Length > 0 ? path : "/",
                ["host"] = JsonSerializer.SerializeToNode(host.Split(',', StringSplitOptions.RemoveEmptyEntries))
            };
        else if (network == "kcp")
            stream["kcpSettings"] = new JsonObject
            {
                ["header"] = new JsonObject { ["type"] = query.GetValueOrDefault("headerType", "none") },
                ["seed"] = query.GetValueOrDefault("seed", "")
            };
        else if (network == "httpupgrade")
            stream["httpupgradeSettings"] = new JsonObject { ["path"] = path, ["host"] = host };
        else if (network == "xhttp")
            stream["xhttpSettings"] = new JsonObject { ["path"] = path, ["host"] = host };
        return stream;
    }

    private static (string Method, string Password) DecodeShadowsocksUserInfo(string value)
    {
        var decoded = value;
        try { decoded = Encoding.UTF8.GetString(Convert.FromBase64String(PadBase64(value))); } catch { }
        var split = decoded.IndexOf(':');
        if (split <= 0) throw new FormatException("Shadowsocks link must include method and password.");
        return (decoded[..split], decoded[(split + 1)..]);
    }

    private static Dictionary<string, string> ParseQuery(string query)
    {
        var result = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (var part in query.TrimStart('?').Split('&', StringSplitOptions.RemoveEmptyEntries))
        {
            var pair = part.Split('=', 2);
            result[Uri.UnescapeDataString(pair[0].Replace("+", " "))] =
                pair.Length > 1 ? Uri.UnescapeDataString(pair[1].Replace("+", " ")) : "";
        }
        return result;
    }

    private static string NormalizeNetwork(string value) => value.ToLowerInvariant() switch
    {
        "raw" or "tcp" => "tcp",
        "ws" => "ws",
        "grpc" => "grpc",
        "httpupgrade" => "httpupgrade",
        "xhttp" or "splithttp" => "xhttp",
        "h2" or "http" => "http",
        "kcp" or "mkcp" => "kcp",
        var other => throw new FormatException($"The {other} transport is not supported by this Windows importer.")
    };

    private static int ParsePort(string value) =>
        int.TryParse(value, out var port) && port is > 0 and <= 65535
            ? port : throw new FormatException("VMess link has an invalid port.");

    private static string PadBase64(string value)
    {
        var normalized = value.Replace('-', '+').Replace('_', '/');
        return normalized.PadRight(normalized.Length + ((4 - normalized.Length % 4) % 4), '=');
    }
}