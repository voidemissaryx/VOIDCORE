import 'package:flutter/material.dart';

class AccountAvatar extends StatelessWidget {
  const AccountAvatar({super.key, required this.name, this.photoUrl, this.radius = 24, this.backgroundColor, this.foregroundColor});
  final String name;
  final String? photoUrl;
  final double radius;
  final Color? backgroundColor;
  final Color? foregroundColor;

  static String initials(String value) {
    final parts = value.trim().split(RegExp(r'\\s+')).where((part) => part.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return String.fromCharCode(parts.first.runes.first).toUpperCase();
    return '${String.fromCharCode(parts.first.runes.first)}${String.fromCharCode(parts[1].runes.first)}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final url = photoUrl?.trim() ?? '';
    return CircleAvatar(
      radius: radius,
      backgroundColor: backgroundColor ?? const Color(0xFF38245E),
      foregroundColor: foregroundColor ?? const Color(0xFFE3D4FF),
      backgroundImage: url.startsWith('https://') ? NetworkImage(url) : null,
      child: url.startsWith('https://') ? null : Text(
        initials(name),
        style: TextStyle(fontSize: radius * .72, fontWeight: FontWeight.w800),
      ),
    );
  }
}
