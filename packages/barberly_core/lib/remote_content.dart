import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const _remoteContentUrl =
    'https://raw.githubusercontent.com/barberly-dev/Barberly/main/remote-content.json';

class BarberlyRemoteContent {
  const BarberlyRemoteContent({
    required this.enabled,
    required this.title,
    required this.body,
    required this.backgroundColor,
    required this.accentColor,
    this.imageUrl,
  });

  final bool enabled;
  final String title;
  final String body;
  final Color backgroundColor;
  final Color accentColor;
  final Uri? imageUrl;

  static const disabled = BarberlyRemoteContent(
    enabled: false,
    title: '',
    body: '',
    backgroundColor: Color(0xFF171719),
    accentColor: Color(0xFFFFB547),
  );

  factory BarberlyRemoteContent.fromMap(Map<String, dynamic> data) {
    final rawImage = data['imageUrl'];
    final uri = rawImage is String && rawImage.trim().isNotEmpty
        ? Uri.tryParse(rawImage.trim())
        : null;
    return BarberlyRemoteContent(
      enabled: data['enabled'] == true,
      title: _safeText(data['title'], maxLength: 90),
      body: _safeText(data['body'], maxLength: 280),
      backgroundColor: _parseColor(data['backgroundColor'], 0xFF171719),
      accentColor: _parseColor(data['accentColor'], 0xFFFFB547),
      imageUrl: uri?.scheme == 'https' && uri.host.isNotEmpty ? uri : null,
    );
  }
}

String _safeText(dynamic value, {required int maxLength}) {
  if (value is! String) return '';
  final normalized = value.trim();
  return normalized.length > maxLength
      ? normalized.substring(0, maxLength)
      : normalized;
}

Color _parseColor(dynamic value, int fallback) {
  if (value is! String) return Color(fallback);
  final normalized = value.trim().replaceFirst('#', '');
  if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(normalized)) {
    return Color(fallback);
  }
  return Color(0xFF000000 | int.parse(normalized, radix: 16));
}

class BarberlyRemoteContentService {
  const BarberlyRemoteContentService();

  Future<BarberlyRemoteContent> load(String audience) async {
    if (audience != 'barbers' && audience != 'customers') {
      throw ArgumentError.value(audience, 'audience');
    }

    final preferences = await SharedPreferences.getInstance();
    final cacheKey = 'barberly_remote_content_v1_$audience';
    final cached = preferences.getString(cacheKey);
    final cachedContent = _decode(cached, audience);

    try {
      final base = Uri.parse(_remoteContentUrl);
      final uri = base.replace(queryParameters: {
        'v': DateTime.now().microsecondsSinceEpoch.toString(),
      });
      final response = await http.get(
        uri,
        headers: const {
          'Accept': 'application/json',
          'Cache-Control': 'no-cache',
          'Pragma': 'no-cache',
        },
      ).timeout(const Duration(seconds: 7));

      if (response.statusCode != 200) {
        throw Exception('Remote content HTTP ${response.statusCode}');
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map) throw const FormatException('Invalid remote content.');
      final root = Map<String, dynamic>.from(decoded);
      final rawSection = root[audience];
      if (rawSection is! Map) return cachedContent ?? BarberlyRemoteContent.disabled;

      final section = Map<String, dynamic>.from(rawSection);
      final config = BarberlyRemoteContent.fromMap(section);
      await preferences.setString(cacheKey, jsonEncode(section));
      return config;
    } catch (_) {
      return cachedContent ?? BarberlyRemoteContent.disabled;
    }
  }

  BarberlyRemoteContent? _decode(String? value, String audience) {
    if (value == null || value.isEmpty) return null;
    try {
      final decoded = jsonDecode(value);
      if (decoded is! Map) return null;
      return BarberlyRemoteContent.fromMap(
        Map<String, dynamic>.from(decoded),
      );
    } catch (_) {
      return null;
    }
  }
}

class BarberlyRemoteContentCard extends StatefulWidget {
  const BarberlyRemoteContentCard({
    super.key,
    required this.audience,
  });

  final String audience;

  @override
  State<BarberlyRemoteContentCard> createState() =>
      _BarberlyRemoteContentCardState();
}

class _BarberlyRemoteContentCardState extends State<BarberlyRemoteContentCard> {
  late Future<BarberlyRemoteContent> _content;

  @override
  void initState() {
    super.initState();
    _content = const BarberlyRemoteContentService().load(widget.audience);
  }

  @override
  void didUpdateWidget(covariant BarberlyRemoteContentCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.audience != widget.audience) {
      _content = const BarberlyRemoteContentService().load(widget.audience);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<BarberlyRemoteContent>(
      future: _content,
      builder: (context, snapshot) {
        final content = snapshot.data;
        if (content == null || !content.enabled ||
            (content.title.isEmpty && content.body.isEmpty)) {
          return const SizedBox.shrink();
        }

        final foreground = ThemeData.estimateBrightnessForColor(
                  content.backgroundColor,
                ) ==
                Brightness.dark
            ? Colors.white
            : const Color(0xFF171719);

        return Card(
          margin: const EdgeInsets.only(bottom: 14),
          clipBehavior: Clip.antiAlias,
          color: content.backgroundColor,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                if (content.imageUrl != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.network(
                      content.imageUrl.toString(),
                      width: 76,
                      height: 76,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => _remoteContentIcon(
                        content.accentColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                ] else ...[
                  _remoteContentIcon(content.accentColor),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (content.title.isNotEmpty)
                        Text(
                          content.title,
                          style: TextStyle(
                            color: content.accentColor,
                            fontWeight: FontWeight.w900,
                            fontSize: 15,
                          ),
                        ),
                      if (content.body.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Text(
                          content.body,
                          style: TextStyle(
                            color: foreground,
                            height: 1.5,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _remoteContentIcon(Color color) => Container(
        width: 58,
        height: 58,
        decoration: BoxDecoration(
          color: color.withValues(alpha: .15),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Icon(Icons.auto_awesome_rounded, color: color, size: 28),
      );
}
