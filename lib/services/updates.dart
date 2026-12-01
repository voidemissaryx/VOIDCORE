import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class AppUpdate {
  final String version;
  final String notes;
  final String pageUrl;
  final String? apkUrl;

  const AppUpdate({required this.version, required this.notes, required this.pageUrl, this.apkUrl});

  Map<String, dynamic> toJson() => {
    'version': version, 'notes': notes, 'pageUrl': pageUrl, 'apkUrl': apkUrl,
  };

  factory AppUpdate.fromJson(Map<String, dynamic> json) => AppUpdate(
    version: '${json['version'] ?? ''}',
    notes: '${json['notes'] ?? ''}',
    pageUrl: '${json['pageUrl'] ?? ''}',
    apkUrl: json['apkUrl'] is String ? json['apkUrl'] as String : null,
  );
}

class UpdateException implements Exception {
  final String message;
  const UpdateException(this.message);
  @override
  String toString() => message;
}

class ForcedUpdateResult {
  final String installedVersion;
  final AppUpdate? update;
  final bool canContinue;
  final bool checkedOnline;
  final String? message;

  const ForcedUpdateResult({
    required this.installedVersion,
    required this.update,
    required this.canContinue,
    required this.checkedOnline,
    this.message,
  });
}

/// Checks the latest published GitHub release and caches its metadata for offline startup.
class UpdateChecker {
  static const repository = 'voidemissaryx/VOIDCORE';
  static const _latest = 'https://api.github.com/repos/$repository/releases/latest';
  static const _cacheKey = 'voidcore.updates.last_known_release';

  final http.Client client;
  const UpdateChecker(this.client);

  Future<AppUpdate> _fetchLatest(List<String> abis) async {
    final http.Response res;
    try {
      res = await client.get(Uri.parse(_latest),
        headers: const {'Accept': 'application/vnd.github+json'})
        .timeout(const Duration(seconds: 15));
    } catch (e) {
      throw UpdateException("Can't reach GitHub: $e");
    }
    if (res.statusCode == 404) {
      throw const UpdateException('GitHub returned 404. The repository may be private or have no published release; update status is unknown.');
    }
    if (res.statusCode != 200) {
      throw UpdateException('GitHub answered HTTP ${res.statusCode}');
    }

    final Map<String, dynamic> json;
    try {
      json = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      throw const UpdateException('Unexpected answer from GitHub');
    }

    final version = '${json['tag_name'] ?? ''}'.replaceFirst(RegExp(r'^[vV]'), '');
    if (version.isEmpty || compareVersions(version, '0.0.0') == 0) {
      throw const UpdateException('GitHub release has an invalid version tag.');
    }
    final assets = (json['assets'] as List? ?? const []).whereType<Map>();
    String? apkUrl;

    // These names match the APK assets produced by .github/workflows/release.yml.
    for (final abi in abis) {
      final asset = assets.where((a) => '${a['name']}' == 'voidcore-$version-$abi.apk').firstOrNull;
      if (asset != null && asset['browser_download_url'] is String) {
        apkUrl = asset['browser_download_url'] as String;
        break;
      }
    }
    apkUrl ??= assets
        .where((a) => '${a['name']}' == 'voidcore-$version-universal.apk')
        .map((a) => a['browser_download_url'])
        .whereType<String>()
        .firstOrNull;

    return AppUpdate(
      version: version,
      notes: '${json['body'] ?? ''}'.trim(),
      pageUrl: '${json['html_url'] ?? 'https://github.com/$repository/releases'}',
      apkUrl: apkUrl,
    );
  }

  /// On network failure, the last successful result is used. With no cache, fail closed.
  Future<ForcedUpdateResult> checkWithCache({
    required String installed,
    required List<String> abis,
  }) async {
    try {
      final latest = await _fetchLatest(abis);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cacheKey, jsonEncode({
        ...latest.toJson(),
        'checkedAt': DateTime.now().toUtc().toIso8601String(),
      }));
      final update = compareVersions(latest.version, installed) > 0 ? latest : null;
      return ForcedUpdateResult(
        installedVersion: installed,
        update: update,
        canContinue: update == null,
        checkedOnline: true,
      );
    } catch (error) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_cacheKey);
        if (raw != null) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            final cached = AppUpdate.fromJson(Map<String, dynamic>.from(decoded));
            if (cached.version.isNotEmpty && cached.pageUrl.startsWith('https://')) {
              final update = compareVersions(cached.version, installed) > 0 ? cached : null;
              return ForcedUpdateResult(
                installedVersion: installed,
                update: update,
                canContinue: update == null,
                checkedOnline: false,
                message: 'GitHub is unavailable. Using the last saved update check.',
              );
            }
          }
        }
      } catch (_) {
        // A corrupt cache is equivalent to no successful check.
      }
      return ForcedUpdateResult(
        installedVersion: installed,
        update: null,
        canContinue: false,
        checkedOnline: false,
        message: 'Update status could not be verified. Connect to the internet and try again. ($error)',
      );
    }
  }

  Future<AppUpdate?> check({required String installed, required List<String> abis}) async {
    final latest = await _fetchLatest(abis);
    return compareVersions(latest.version, installed) > 0 ? latest : null;
  }
}

int compareVersions(String a, String b) {
  List<int> parts(String v) => v.split(RegExp(r'[+-]')).first.split('.')
      .map((p) => int.tryParse(p) ?? 0).toList();
  final pa = parts(a), pb = parts(b);
  for (var i = 0; i < 3; i++) {
    final x = i < pa.length ? pa[i] : 0;
    final y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}
