import 'dart:convert';
import 'package:http/http.dart' as http;

class StalkerChannel {
  final String name;
  final String cmd;
  final String logo;
  final String groupTitle;

  const StalkerChannel({
    required this.name,
    required this.cmd,
    required this.logo,
    required this.groupTitle,
  });
}

class StalkerPortalService {
  static String _normalizePortalEndpoint(String rawPortalUrl) {
    var url = rawPortalUrl.trim();
    if (url.endsWith('/')) url = url.substring(0, url.length - 1);
    if (url.endsWith('/c')) url = url.substring(0, url.length - 2);
    if (!url.endsWith('portal.php')) {
      url = '$url/portal.php';
    }
    return url;
  }

  static Map<String, String> _headers(String mac, {String? token}) {
    final encodedMac = Uri.encodeComponent(mac.trim().toUpperCase());
    return {
      'User-Agent': 'Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 (KHTML, like Gecko) MAG200 stbapp ver: 2 rev: 250 Safari/533.3',
      'X-User-Agent': 'Model: MAG250; Link: WiFi',
      'Cookie': 'mac=$encodedMac; stb_lang=en; timezone=America%2FNew_York',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  static Future<String> handshake(String portalUrl, String mac) async {
    final endpoint = _normalizePortalEndpoint(portalUrl);
    final uri = Uri.parse('$endpoint?type=stb&action=handshake&token=&JsHttpRequest=1-xml');
    final resp = await http.get(uri, headers: _headers(mac)).timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) {
      throw Exception('Stalker handshake failed (HTTP ${resp.statusCode})');
    }
    final decoded = jsonDecode(resp.body);
    final token = (decoded['js']?['token'] ?? '').toString();
    if (token.isEmpty) throw Exception('Stalker portal returned an empty auth token.');
    return token;
  }

  static Future<List<StalkerChannel>> fetchChannels(String portalUrl, String mac) async {
    final endpoint = _normalizePortalEndpoint(portalUrl);
    final token = await handshake(portalUrl, mac);
    final headers = _headers(mac, token: token);

    // 1. Fetch genres/categories
    final genreMap = <String, String>{};
    try {
      final gUri = Uri.parse('$endpoint?type=itv&action=get_genres&JsHttpRequest=1-xml');
      final gResp = await http.get(gUri, headers: headers).timeout(const Duration(seconds: 15));
      if (gResp.statusCode == 200) {
        final gJson = jsonDecode(gResp.body)['js'];
        if (gJson is List) {
          for (final g in gJson) {
            if (g is Map) {
              genreMap[(g['id'] ?? '').toString()] = (g['title'] ?? 'General').toString();
            }
          }
        }
      }
    } catch (_) {}

    // 2. Fetch all ITV channels
    final cUri = Uri.parse('$endpoint?type=itv&action=get_all_channels&JsHttpRequest=1-xml');
    final cResp = await http.get(cUri, headers: headers).timeout(const Duration(seconds: 30));
    if (cResp.statusCode != 200) {
      throw Exception('Stalker channel list failed (HTTP ${cResp.statusCode})');
    }

    final rawData = jsonDecode(cResp.body)['js']?['data'];
    if (rawData is! List) return [];

    final channels = <StalkerChannel>[];
    for (final item in rawData) {
      if (item is! Map) continue;
      final name = (item['name'] ?? 'Unknown').toString().trim();
      final cmd = (item['cmd'] ?? '').toString().trim();
      if (cmd.isEmpty) continue;
      final logo = (item['logo'] ?? '').toString().trim();
      final genreId = (item['tv_genre_id'] ?? '').toString();
      channels.add(
        StalkerChannel(
          name: name,
          cmd: cmd,
          logo: logo,
          groupTitle: genreMap[genreId] ?? 'Stalker TV',
        ),
      );
    }
    return channels;
  }

  static Future<String> resolveStreamUrl(String portalUrl, String mac, String cmd) async {
    final endpoint = _normalizePortalEndpoint(portalUrl);
    final token = await handshake(portalUrl, mac);
    final encodedCmd = Uri.encodeComponent(cmd);
    final uri = Uri.parse('$endpoint?type=itv&action=create_link&cmd=$encodedCmd&JsHttpRequest=1-xml');
    final resp = await http.get(uri, headers: _headers(mac, token: token)).timeout(const Duration(seconds: 15));
    if (resp.statusCode == 200) {
      final rawCmd = (jsonDecode(resp.body)['js']?['cmd'] ?? '').toString().trim();
      if (rawCmd.isNotEmpty) {
        // Strip leading "ffmpeg " or "ffrt " prefix if present
        final parts = rawCmd.split(' ');
        return parts.last;
      }
    }
    return cmd.split(' ').last;
  }
}
