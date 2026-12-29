import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'voidcore_auth.dart';

/// Supabase-backed store and wallet operations. All financial mutations use SQL RPCs.
class MonetizationService {
  static const _url = String.fromEnvironment('SUPABASE_URL');
  static const _key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  final VoidcoreAuthService _auth = VoidcoreAuthService();
  String get _base => _url.replaceAll(RegExp(r'/+$'), '');

  Future<Map<String, String>> _headers({bool json = false}) async {
    final token = await _auth.accessTokenForApi();
    if (token == null) throw Exception('Sign in to use the VOIDCORE Store.');
    return {
      'apikey': _key,
      'Authorization': 'Bearer $token',
      if (json) 'Content-Type': 'application/json',
    };
  }

  Future<List<Map<String, dynamic>>> _rows(String table, String query) async {
    if (_url.isEmpty || _key.isEmpty) throw Exception('Store service is not configured.');
    final response = await http.get(
      Uri.parse('$_base/rest/v1/$table?$query'),
      headers: await _headers(),
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_message(response.body, 'Could not load $table.'));
    }
    final value = jsonDecode(response.body);
    return (value as List).whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<Map<String, dynamic>> _rpc(String name, Map<String, dynamic> body) async {
    final response = await http.post(
      Uri.parse('$_base/rest/v1/rpc/$name'),
      headers: await _headers(json: true),
      body: jsonEncode(body),
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_message(response.body, 'The transaction could not be completed.'));
    }
    if (response.body.isEmpty) return {};
    final value = jsonDecode(response.body);
    if (value is Map) return Map<String, dynamic>.from(value);
    return {'result': value};
  }

  String _message(String body, String fallback) {
    try {
      final value = jsonDecode(body);
      if (value is Map) {
        return (value['message'] ?? value['error_description'] ?? value['error'] ?? value['details'] ?? fallback).toString();
      }
    } catch (_) {}
    return fallback;
  }

  String _uuid() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0,8)}-${hex.substring(8,12)}-${hex.substring(12,16)}-${hex.substring(16,20)}-${hex.substring(20)}';
  }

  /// Returns the authenticated user's current subscription entitlement from Supabase.
  Future<Map<String, dynamic>> getVpnAccess() => _rpc('get_vpn_access', const {});

  Future<Map<String, dynamic>> loadStore() async {
    final user = await _auth.currentUser();
    final userId = user?['id']?.toString();
    if (userId == null || userId.isEmpty || user?['_offline_session'] == true) {
      throw Exception('Sign in with an active internet connection to open the Store.');
    }
    final results = await Future.wait([
      _rows('subscription_plans', 'select=*&is_active=eq.true&order=sort_order.asc'),
      _rows('vcoin_packages', 'select=*&is_active=eq.true&order=sort_order.asc'),
      _rows('payment_methods', 'select=*&is_active=eq.true&order=sort_order.asc'),
      _rows('wallets', 'select=balance&user_id=eq.$userId'),
      _rows('wallet_transactions', 'select=*&user_id=eq.$userId&order=created_at.desc&limit=30'),
      _rows('user_subscriptions', 'select=*,subscription_plans(name,tier_key,daily_quota_bytes)&user_id=eq.$userId&status=eq.active&expires_at=gt.${Uri.encodeComponent(DateTime.now().toUtc().toIso8601String())}&order=expires_at.desc&limit=1'),
      _rows('orders', 'select=*&user_id=eq.$userId&order=created_at.desc&limit=30'),
      _rows('notifications', 'select=*&user_id=eq.$userId&order=created_at.desc&limit=20'),
      _rows('store_categories', 'select=*&is_active=eq.true&order=sort_order.asc'),
    ]);
    return {
      'plans': results[0], 'packages': results[1], 'payment_methods': results[2],
      'balance': results[3].isEmpty ? 0 : (results[3].first['balance'] as num).toInt(),
      'transactions': results[4], 'subscriptions': results[5], 'orders': results[6],
      'notifications': results[7], 'categories': results[8],
    };
  }

  Future<Map<String, dynamic>> validatePromoCode({required String itemType, required String itemId, required String paymentMethod, required String code}) =>
      _rpc('validate_promo_code', {'p_item_type': itemType, 'p_item_id': itemId, 'p_payment_method': paymentMethod, 'p_code': code.trim().toUpperCase()});

  Future<Map<String, dynamic>> buySubscriptionWithVcoins(String planId, {String? promoCode}) =>
      _rpc('purchase_subscription_with_vcoins', {
        'p_plan_id': planId, 'p_idempotency_key': _uuid(), 'p_promo_code': promoCode,
      });

  Future<Map<String, dynamic>> createCashOrder({
    required String itemType,
    required String itemId,
    required String paymentMethodId,
    String? promoCode,
  }) => _rpc('create_manual_cash_order', {
    'p_item_type': itemType, 'p_item_id': itemId,
    'p_payment_method_id': paymentMethodId, 'p_idempotency_key': _uuid(),
    'p_promo_code': promoCode,
  });

  Future<void> uploadReceipt({
    required String orderId,
    required String userId,
    required String fileName,
    required List<int> bytes,
    required String mimeType,
  }) async {
    if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
      throw Exception('Choose a receipt smaller than 5 MB.');
    }
    final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final path = '$userId/$orderId-${DateTime.now().millisecondsSinceEpoch}-$safeName';
    final headers = await _headers();
    final response = await http.post(
      Uri.parse('$_base/storage/v1/object/voidcore-payment-receipts/$path'),
      headers: {
        ...headers, 'Content-Type': mimeType, 'x-upsert': 'false',
      },
      body: bytes,
    ).timeout(const Duration(minutes: 1));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_message(response.body, 'Receipt upload failed.'));
    }
    await _rpc('submit_cash_order_receipt', {
      'p_order_id': orderId, 'p_receipt_path': path,
    });
  }

  Future<List<Map<String, dynamic>>> adminList(String table, {String query = 'select=*&order=created_at.desc&limit=100'}) async {
    final response = await http.get(
      Uri.parse('$_base/rest/v1/$table?$query'),
      headers: await _headers(),
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_message(response.body, 'Could not load $table.'));
    }
    final value = jsonDecode(response.body);
    return (value as List).whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<void> adminInsert(String table, Map<String, dynamic> values) async {
    final response = await http.post(
      Uri.parse('$_base/rest/v1/$table'),
      headers: {...await _headers(json: true), 'Prefer': 'return=minimal'},
      body: jsonEncode(values),
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_message(response.body, 'Could not save $table.'));
    }
  }

  Future<void> adminUpdate(String table, String id, Map<String, dynamic> values) async {
    final response = await http.patch(
      Uri.parse('$_base/rest/v1/$table?id=eq.$id'),
      headers: {...await _headers(json: true), 'Prefer': 'return=minimal'},
      body: jsonEncode(values),
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_message(response.body, 'Could not update $table.'));
    }
  }

  Future<void> adminDelete(String table, String id) async {
    final response = await http.delete(
      Uri.parse('$_base/rest/v1/$table?id=eq.$id'),
      headers: await _headers(),
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_message(response.body, 'Could not delete $table.'));
    }
  }

  Future<Map<String, dynamic>> reviewCashOrder({
    required String orderId,
    required bool approve,
    String? reason,
  }) => _rpc('admin_review_cash_order', {
    'p_order_id': orderId,
    'p_approve': approve,
    'p_rejection_reason': reason,
  });

  Future<String> createReceiptSignedUrl(String path) async {
    final encoded = path.split('/').map(Uri.encodeComponent).join('/');
    final response = await http.post(
      Uri.parse('$_base/storage/v1/object/sign/voidcore-payment-receipts/$encoded'),
      headers: await _headers(json: true),
      body: jsonEncode({'expiresIn': 3600}),
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_message(response.body, 'Could not open payment receipt.'));
    }
    final value = jsonDecode(response.body);
    final signed = value is Map ? value['signedURL']?.toString() : null;
    if (signed == null || signed.isEmpty) throw Exception('Receipt URL was not returned.');
    return signed.startsWith('http') ? signed : '$_base/storage/v1$signed';
  }


  Future<int> adminAdjustVcoins({required String userId, required int amount, required String description}) async {
    final result = await _rpc('admin_adjust_vcoins', {
      'p_user_id': userId, 'p_amount': amount, 'p_description': description,
    });
    final value = result['result'] ?? result['balance'];
    return (value as num?)?.toInt() ?? 0;
  }

  Future<String> adminGrantSubscription({required String userId, required String planId, required int durationDays, bool unlimited = false}) async {
    final result = await _rpc('admin_grant_subscription', {
      'p_user_id': userId, 'p_plan_id': planId, 'p_duration_days': durationDays, 'p_is_unlimited': unlimited,
    });
    return (result['result'] ?? result['order_id'] ?? '').toString();
  }

}
