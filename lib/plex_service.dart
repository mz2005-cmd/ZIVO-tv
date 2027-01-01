import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const String kPlexTokenPref = 'zivo_plex_token';
const String kPlexServerUrlPref = 'zivo_plex_server_url';
const String kPlexServerNamePref = 'zivo_plex_server_name';
const String kPlexClientIdPref = 'zivo_plex_client_id';

typedef PlexStringMap = Map<String, String>;
typedef PlexServerList = List<PlexServerInfo>;
typedef PlexMediaList = List<PlexMediaItem>;

class PlexPin {
  final int id;
  final String code;

  const PlexPin({required this.id, required this.code});
}

class PlexServerInfo {
  final String name;
  final String uri;
  final String accessToken;
  final bool isLocal;

  const PlexServerInfo({
    required this.name,
    required this.uri,
    required this.accessToken,
    required this.isLocal,
  });
}

class PlexMediaItem {
  final String ratingKey;
  final String title;
  final String posterUrl;
  final String synopsis;
  final String year;
  final String rating;
  final String streamUrl;
  final int addedAt;
  final int index;
  final int viewOffsetMs;
  final int durationMs;

  const PlexMediaItem({
    required this.ratingKey,
    required this.title,
    required this.posterUrl,
    required this.synopsis,
    required this.year,
    required this.rating,
    required this.streamUrl,
    this.addedAt = 0,
    this.index = 0,
    this.viewOffsetMs = 0,
    this.durationMs = 0,
  });
}

class PlexService {
  static Future<String> _getClientId() async {
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString(kPlexClientIdPref) ?? '';
    if (id.isEmpty) {
      final rand = Random.secure();
      id = 'zivo-${List.generate(16, (_) => rand.nextInt(16).toRadixString(16)).join()}';
      await prefs.setString(kPlexClientIdPref, id);
    }
    return id;
  }

  static Future<PlexStringMap> _plexHeaders({
    String? token,
    String? sessionId,
  }) async {
    final clientId = await _getClientId();
    return {
      'Accept': 'application/json',
      'X-Plex-Product': 'ZIVO',
      'X-Plex-Version': '2.0',
      'X-Plex-Platform': 'Android TV',
      'X-Plex-Device': 'ZIVO Player',
      'X-Plex-Client-Identifier': clientId,
      if (sessionId != null && sessionId.isNotEmpty) 'X-Plex-Session-Identifier': sessionId,
      if (token != null && token.isNotEmpty) 'X-Plex-Token': token,
    };
  }

  static Future<bool> isConfigured() async {
    final prefs = await SharedPreferences.getInstance();
    final token = (prefs.getString(kPlexTokenPref) ?? '').trim();
    final server = (prefs.getString(kPlexServerUrlPref) ?? '').trim();
    return token.isNotEmpty && server.isNotEmpty;
  }

  static Future<PlexStringMap> getSavedConfig() async {
    final prefs = await SharedPreferences.getInstance();
    return {
      'token': (prefs.getString(kPlexTokenPref) ?? '').trim(),
      'serverUrl': (prefs.getString(kPlexServerUrlPref) ?? '').trim().replaceAll(RegExp(r'/+$'), ''),
      'serverName': (prefs.getString(kPlexServerNamePref) ?? '').trim(),
    };
  }

  static Future<bool> saveConfig({
    required String token,
    required String serverUrl,
    required String serverName,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kPlexTokenPref, token.trim());
    await prefs.setString(kPlexServerUrlPref, serverUrl.trim().replaceAll(RegExp(r'/+$'), ''));
    await prefs.setString(kPlexServerNamePref, serverName.trim());
    return true;
  }

  static Future<bool> clearConfig() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(kPlexTokenPref);
    await prefs.remove(kPlexServerUrlPref);
    await prefs.remove(kPlexServerNamePref);
    return true;
  }

  /// Step 1 of plex.tv/link PIN login
  static Future<PlexPin> requestPin() async {
    final headers = await _plexHeaders();
    final uri = Uri.parse('https://plex.tv/api/v2/pins?strong=false');
    final resp = await http.post(uri, headers: headers).timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200 && resp.statusCode != 201) {
      throw Exception('Plex PIN request failed (HTTP ${resp.statusCode})');
    }
    final data = jsonDecode(resp.body) as Map;
    final id = (data['id'] as num?)?.toInt() ?? 0;
    final code = (data['code'] ?? '').toString().trim();
    if (id == 0 || code.isEmpty) {
      throw Exception('Invalid PIN response from plex.tv');
    }
    return PlexPin(id: id, code: code);
  }

  /// Step 2: Poll until the user enters the code at plex.tv/link
  static Future<String?> pollPinToken(int pinId) async {
    final headers = await _plexHeaders();
    final uri = Uri.parse('https://plex.tv/api/v2/pins/$pinId');
    final resp = await http.get(uri, headers: headers).timeout(const Duration(seconds: 10));
    if (resp.statusCode != 200) return null;
    final data = jsonDecode(resp.body) as Map;
    final token = (data['authToken'] ?? '').toString().trim();
    return token.isEmpty ? null : token;
  }

  /// Step 3: Discover all Plex Media Servers accessible to this account
  static Future<PlexServerList> discoverServers(String accountToken) async {
    final headers = await _plexHeaders(token: accountToken);
    final uri = Uri.parse('https://plex.tv/api/v2/resources?includeHttps=1&includeRelay=1');
    final resp = await http.get(uri, headers: headers).timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) {
      throw Exception('Could not load Plex servers (HTTP ${resp.statusCode})');
    }

    final list = jsonDecode(resp.body);
    if (list is! List) return [];

    final servers = <PlexServerInfo>[];
    for (final res in list) {
      if (res is! Map) continue;
      final provides = (res['provides'] ?? '').toString();
      if (!provides.contains('server')) continue;

      final name = (res['name'] ?? 'Plex Server').toString();
      final serverToken = (res['accessToken'] ?? accountToken).toString();
      final connections = (res['connections'] as List?) ?? [];
      if (connections.isEmpty) continue;

      final sorted = connections.whereType().toList()
        ..sort((a, b) {
          int score(Map c) {
            final local = c['local'] == true ? 0 : 2;
            final relay = c['relay'] == true ? 4 : 0;
            return local + relay;
          }

          return score(a).compareTo(score(b));
        });

      String chosenUri = (sorted.first['uri'] ?? '').toString();
      bool chosenLocal = sorted.first['local'] == true;

      for (final conn in sorted.take(3)) {
        final candidate = (conn['uri'] ?? '').toString();
        if (candidate.isEmpty) continue;
        try {
          final ping = await http
              .get(
                Uri.parse('$candidate/identity'),
                headers: {'X-Plex-Token': serverToken, 'Accept': 'application/json'},
              )
              .timeout(const Duration(seconds: 3));
          if (ping.statusCode == 200) {
            chosenUri = candidate;
            chosenLocal = conn['local'] == true;
            break;
          }
        } catch (_) {}
      }

      if (chosenUri.isNotEmpty) {
        servers.add(PlexServerInfo(
          name: name,
          uri: chosenUri.replaceAll(RegExp(r'/+$'), ''),
          accessToken: serverToken,
          isLocal: chosenLocal,
        ));
      }
    }
    return servers;
  }

  /// Fetch Movies ('movie') or TV Shows ('show') from all matching Plex libraries
  static Future<PlexMediaList> fetchLibraryItems({
    required String type,
    int limit = 200,
  }) async {
    final cfg = await getSavedConfig();
    final server = cfg['serverUrl'] ?? '';
    final token = cfg['token'] ?? '';
    if (server.isEmpty || token.isEmpty) return [];

    final headers = await _plexHeaders(token: token);
    final secResp = await http
        .get(Uri.parse('$server/library/sections'), headers: headers)
        .timeout(const Duration(seconds: 12));
    if (secResp.statusCode != 200) return [];

    final secData = jsonDecode(secResp.body);
    final dirs = (secData['MediaContainer']?['Directory'] as List?) ?? [];

    final results = <PlexMediaItem>[];
    for (final d in dirs) {
      if (d is! Map) continue;
      if ((d['type'] ?? '').toString() != type) continue;
      final key = (d['key'] ?? '').toString();
      if (key.isEmpty) continue;

      final itemsResp = await http
          .get(
            Uri.parse('$server/library/sections/$key/all?X-Plex-Container-Start=0&X-Plex-Container-Size=$limit'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 20));
      if (itemsResp.statusCode != 200) continue;

      final metaList = (jsonDecode(itemsResp.body)['MediaContainer']?['Metadata'] as List?) ?? [];
      for (final m in metaList) {
        if (m is! Map) continue;
        final ratingKey = (m['ratingKey'] ?? '').toString();
        if (ratingKey.isEmpty) continue;

        final thumb = (m['thumb'] ?? '').toString();
        final posterUrl = thumb.isNotEmpty ? '$server$thumb?X-Plex-Token=$token' : '';

        String streamUrl = '';
        if (type == 'movie') {
          final media = (m['Media'] as List?) ?? [];
          if (media.isNotEmpty && media.first is Map) {
            final parts = (media.first['Part'] as List?) ?? [];
            if (parts.isNotEmpty && parts.first is Map) {
              final partKey = (parts.first['key'] ?? '').toString();
              if (partKey.isNotEmpty) {
                streamUrl = '$server$partKey?X-Plex-Token=$token';
              }
            }
          }
        }

        results.add(PlexMediaItem(
          ratingKey: ratingKey,
          title: (m['title'] ?? 'Untitled').toString().trim(),
          posterUrl: posterUrl,
          synopsis: (m['summary'] ?? '').toString().trim(),
          year: (m['year'] ?? '').toString(),
          rating: (m['audienceRating'] ?? m['rating'] ?? '').toString(),
          streamUrl: streamUrl,
          addedAt: (m['addedAt'] as num?)?.toInt() ?? 0,
          viewOffsetMs: (m['viewOffset'] as num?)?.toInt() ?? 0,
          durationMs: (m['duration'] as num?)?.toInt() ?? 0,
        ));
      }
    }
    return results;
  }

  /// Fetch Seasons for a TV Show, or Episodes for a Season
  static Future<PlexMediaList> fetchChildren(String parentRatingKey) async {
    final cfg = await getSavedConfig();
    final server = cfg['serverUrl'] ?? '';
    final token = cfg['token'] ?? '';
    if (server.isEmpty || token.isEmpty) return [];

    final headers = await _plexHeaders(token: token);
    final resp = await http
        .get(Uri.parse('$server/library/metadata/$parentRatingKey/children'), headers: headers)
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) return [];

    final metaList = (jsonDecode(resp.body)['MediaContainer']?['Metadata'] as List?) ?? [];
    final items = <PlexMediaItem>[];
    for (final m in metaList) {
      if (m is! Map) continue;
      final ratingKey = (m['ratingKey'] ?? '').toString();
      if (ratingKey.isEmpty) continue;

      final thumb = (m['thumb'] ?? '').toString();
      final posterUrl = thumb.isNotEmpty ? '$server$thumb?X-Plex-Token=$token' : '';

      String streamUrl = '';
      final media = (m['Media'] as List?) ?? [];
      if (media.isNotEmpty && media.first is Map) {
        final parts = (media.first['Part'] as List?) ?? [];
        if (parts.isNotEmpty && parts.first is Map) {
          final partKey = (parts.first['key'] ?? '').toString();
          if (partKey.isNotEmpty) {
            streamUrl = '$server$partKey?X-Plex-Token=$token';
          }
        }
      }

      items.add(PlexMediaItem(
        ratingKey: ratingKey,
        title: (m['title'] ?? 'Untitled').toString().trim(),
        posterUrl: posterUrl,
        synopsis: (m['summary'] ?? '').toString().trim(),
        year: (m['year'] ?? '').toString(),
        rating: (m['rating'] ?? '').toString(),
        streamUrl: streamUrl,
        addedAt: (m['addedAt'] as num?)?.toInt() ?? 0,
        index: (m['index'] as num?)?.toInt() ?? 0,
        viewOffsetMs: (m['viewOffset'] as num?)?.toInt() ?? 0,
        durationMs: (m['duration'] as num?)?.toInt() ?? 0,
      ));
    }
    return items;
  }

  /// Sync live playback progress back to Plex (updates Continue Watching & Tautulli)
  static Future<bool> reportTimeline({
    required String ratingKey,
    required String state,
    required int timeMs,
    required int durationMs,
    String? sessionId,
  }) async {
    if (ratingKey.isEmpty) return false;
    try {
      final cfg = await getSavedConfig();
      final server = cfg['serverUrl'] ?? '';
      final token = cfg['token'] ?? '';
      if (server.isEmpty || token.isEmpty) return false;

      final headers = await _plexHeaders(token: token, sessionId: sessionId);
      final keyParam = Uri.encodeComponent('/library/metadata/$ratingKey');
      final uri = Uri.parse(
        '$server/:/timeline?ratingKey=$ratingKey&key=$keyParam'
        '&state=$state&time=$timeMs&duration=$durationMs',
      );
      await http.get(uri, headers: headers).timeout(const Duration(seconds: 6));
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Mark a Plex movie or episode as watched (>= 90% completed)
  static Future<bool> scrobble(String ratingKey) async {
    if (ratingKey.isEmpty) return false;
    try {
      final cfg = await getSavedConfig();
      final server = cfg['serverUrl'] ?? '';
      final token = cfg['token'] ?? '';
      if (server.isEmpty || token.isEmpty) return false;

      final headers = await _plexHeaders(token: token);
      final uri = Uri.parse(
        '$server/:/scrobble?identifier=com.plexapp.plugins.library&key=$ratingKey',
      );
      await http.get(uri, headers: headers).timeout(const Duration(seconds: 6));
      return true;
    } catch (_) {
      return false;
    }
  }
}
