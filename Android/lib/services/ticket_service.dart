import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'voidcore_auth.dart';

class TicketService {
  TicketService([VoidcoreAuthService? auth]) : _auth = auth ?? VoidcoreAuthService();
  final VoidcoreAuthService _auth;
  String get _base => const String.fromEnvironment('SUPABASE_URL').replaceAll(RegExp(r'/+$'), '');
  String get _key => const String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  Future<Map<String, dynamic>> request(Map<String, dynamic> body) async {
    if (_base.isEmpty || _key.isEmpty) {
      throw Exception('Support is not configured in this app build. Check the Supabase URL and publishable key build settings.');
    }
    final user = await _auth.currentUser();
    if (user == null || user['_offline_session'] == true) {
      throw Exception('Sign in with an active internet connection to use Support Tickets.');
    }
    final token = await _auth.accessTokenForApi();
    if (token == null || token.isEmpty) throw Exception('Your session expired. Sign in again.');
    final response = await http.post(
      Uri.parse('$_base/functions/v1/support-tickets'),
      headers: {
        'apikey': _key,
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
      body: jsonEncode(body),
    ).timeout(const Duration(seconds: 25));

    Map<String, dynamic>? data;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) data = Map<String, dynamic>.from(decoded);
    } on FormatException {
      // Supabase gateways can return plain text/HTML for proxy and deployment errors.
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = data?['error'] ??
          data?['message'] ??
          data?['error_description'] ??
          data?['msg'];
      final detail = message?.toString().trim();
      if (detail != null && detail.isNotEmpty) {
        final code = data?['code']?.toString();
        throw Exception(code == null || code.isEmpty ? detail : '$detail (code: $code)');
      }
      final bodyText = response.body.trim();
      final excerpt = bodyText.isEmpty
          ? 'empty response'
          : bodyText.substring(0, bodyText.length > 240 ? 240 : bodyText.length);
      throw Exception('Support server returned HTTP ${response.statusCode}: $excerpt');
    }
    if (data == null) throw Exception('Invalid support server response (HTTP ${response.statusCode}).');
    return data;
  }

  Future<List<Map<String, dynamic>>> list({bool admin = false, String? status, String? priority, bool unassigned = false}) async {
    final data = await request({'action': 'list', if (admin) 'admin': true, if (admin && status != null) 'status': status, if (admin && priority != null) 'priority': priority, if (admin && unassigned) 'unassigned': true});
    return (data['tickets'] as List? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<Map<String, dynamic>> create({required String subject, required String category, required String priority, required String description}) async =>
      request({'action': 'create', 'subject': subject, 'category': category, 'priority': priority, 'description': description});

  Future<Map<String, dynamic>> messages(String ticketId) async => request({'action': 'messages', 'ticketId': ticketId});

  Future<Map<String, dynamic>> reply(String ticketId, String message, List<Map<String, dynamic>> attachments, {String? replyToId}) async =>
      request({'action': 'reply', 'ticketId': ticketId, 'message': message, 'attachments': attachments, if (replyToId != null) 'replyToId': replyToId});

  Future<Map<String, dynamic>> upload(String ticketId, String name, String mime, Uint8List bytes, {int? durationMs}) async {
    final init = await request({'action': 'upload-url', 'ticketId': ticketId, 'name': name, 'mime': mime, 'size': bytes.length});
    final path = (init['path'] ?? '').toString();
    final uploadToken = (init['token'] ?? '').toString();
    final bucket = (init['bucket'] ?? 'support-ticket-files').toString();
    final url = Uri.parse('$_base/storage/v1/object/upload/sign/$bucket/${path.split('/').map(Uri.encodeComponent).join('/')}?token=${Uri.encodeQueryComponent(uploadToken)}');
    final accessToken = await _auth.accessTokenForApi();
    if (accessToken == null || accessToken.isEmpty) throw Exception('Your session expired. Sign in again.');
    final response = await http.put(url, headers: {
      'apikey': _key, 'Authorization': 'Bearer $accessToken',
      'Content-Type': mime, 'x-upsert': 'false',
    }, body: bytes).timeout(const Duration(minutes: 2));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Upload failed: ${response.body}');
    }
    return {'path': path, 'name': init['name'], 'mime': mime, 'size': bytes.length, if (durationMs != null) 'duration_ms': durationMs};
  }

  Future<Uri> downloadUrl(String ticketId, String path) async {
    final data = await request({'action': 'download-url', 'ticketId': ticketId, 'path': path});
    final value = Uri.parse((data['url'] ?? '').toString());
    return value.hasScheme ? value : Uri.parse('$_base/storage/v1$value');
  }

  Future<void> updateTicket(String id, Map<String, dynamic> changes) async =>
      request({'action': 'update-ticket', 'ticketId': id, ...changes});

  Future<void> addInternalNote(String id, String note) async =>
      request({'action': 'internal-note', 'ticketId': id, 'note': note});

  Future<void> updateMessage(String ticketId, String messageId, String message) async =>
      request({'action': 'update-message', 'ticketId': ticketId, 'messageId': messageId, 'message': message});

  Future<void> deleteAttachment(String ticketId, String messageId, int index) async =>
      request({'action': 'delete-attachment', 'ticketId': ticketId, 'messageId': messageId, 'index': index});

  Future<void> deleteMessage(String ticketId, String messageId, {bool forEveryone = false}) async =>
      request({'action': 'delete-message', 'ticketId': ticketId, 'messageId': messageId, 'forEveryone': forEveryone});

  Future<void> deleteTicket(String id) async => request({'action': 'delete-ticket', 'ticketId': id});

  Future<void> renameAttachment(String ticketId, String messageId, int index, String name) async =>
      request({'action': 'rename-attachment', 'ticketId': ticketId, 'messageId': messageId, 'index': index, 'name': name});
}
