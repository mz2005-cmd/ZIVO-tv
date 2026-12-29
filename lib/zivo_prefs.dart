import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class HomeSectionConfig {
  final String id;
  final String title;
  final bool enabled;

  const HomeSectionConfig({
    required this.id,
    required this.title,
    required this.enabled,
  });

  HomeSectionConfig copyWith({String? title, bool? enabled}) {
    return HomeSectionConfig(
      id: id,
      title: title ?? this.title,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'enabled': enabled,
      };

  factory HomeSectionConfig.fromJson(Map<String, dynamic> json) {
    return HomeSectionConfig(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      enabled: json['enabled'] == true,
    );
  }
}

class WatchProgressItem {
  final String id;
  final String type; // 'movie' or 'series'
  final String title;
  final String poster;
  final String streamUrl;
  final int positionSec;
  final int durationSec;
  final int season;
  final int episode;
  final String episodeTitle;
  final int updatedAt;

  const WatchProgressItem({
    required this.id,
    required this.type,
    required this.title,
    required this.poster,
    required this.streamUrl,
    required this.positionSec,
    required this.durationSec,
    this.season = 0,
    this.episode = 0,
    this.episodeTitle = '',
    required this.updatedAt,
  });

  double get progressRatio {
    if (durationSec <= 0) return 0.0;
    return (positionSec / durationSec).clamp(0.0, 1.0);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'title': title,
        'poster': poster,
        'streamUrl': streamUrl,
        'positionSec': positionSec,
        'durationSec': durationSec,
        'season': season,
        'episode': episode,
        'episodeTitle': episodeTitle,
        'updatedAt': updatedAt,
      };

  factory WatchProgressItem.fromJson(Map<String, dynamic> json) {
    return WatchProgressItem(
      id: (json['id'] ?? '').toString(),
      type: (json['type'] ?? 'movie').toString(),
      title: (json['title'] ?? '').toString(),
      poster: (json['poster'] ?? '').toString(),
      streamUrl: (json['streamUrl'] ?? '').toString(),
      positionSec: (json['positionSec'] as num?)?.toInt() ?? 0,
      durationSec: (json['durationSec'] as num?)?.toInt() ?? 0,
      season: (json['season'] as num?)?.toInt() ?? 0,
      episode: (json['episode'] as num?)?.toInt() ?? 0,
      episodeTitle: (json['episodeTitle'] ?? '').toString(),
      updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

class WatchedChannelStat {
  final String name;
  final String url;
  final String logo;
  final String group;
  final int count;
  final int lastWatched;

  const WatchedChannelStat({
    required this.name,
    required this.url,
    required this.logo,
    required this.group,
    required this.count,
    required this.lastWatched,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'url': url,
        'logo': logo,
        'group': group,
        'count': count,
        'lastWatched': lastWatched,
      };

  factory WatchedChannelStat.fromJson(Map<String, dynamic> json) {
    return WatchedChannelStat(
      name: (json['name'] ?? '').toString(),
      url: (json['url'] ?? '').toString(),
      logo: (json['logo'] ?? '').toString(),
      group: (json['group'] ?? '').toString(),
      count: (json['count'] as num?)?.toInt() ?? 1,
      lastWatched: (json['lastWatched'] as num?)?.toInt() ?? 0,
    );
  }
}

class ZivoPrefs {
  static const String _homeSectionsKey = 'zivo_home_sections_v1';
  static const String _watchProgressKey = 'zivo_vod_progress_v1';
  static const String _topChannelsKey = 'zivo_top_channels_v1';
  static const String _searchHistoryKey = 'zivo_search_history_v1';
  static const String _tmdbApiKey = 'zivo_tmdb_api_key';

  static const List<HomeSectionConfig> defaultHomeSections = [
    HomeSectionConfig(id: 'continue_movies', title: 'Continue Watching Movies', enabled: true),
    HomeSectionConfig(id: 'continue_series', title: 'Continue Watching Series', enabled: true),
    HomeSectionConfig(id: 'top_channels', title: 'Top 10 Watched Channels', enabled: true),
    HomeSectionConfig(id: 'trending_vod', title: 'Trending VOD', enabled: true),
    HomeSectionConfig(id: 'recent_vod', title: 'Recently Added VOD', enabled: true),
  ];

  static String formatTimestamp(int totalSeconds) {
    final safe = totalSeconds < 0 ? 0 : totalSeconds;
    final h = (safe ~/ 3600).toString().padLeft(2, '0');
    final m = ((safe % 3600) ~/ 60).toString().padLeft(2, '0');
    final s = (safe % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  // ---------------- HOME DASHBOARD SECTIONS ----------------

  static Future<List<HomeSectionConfig>> getHomeSections() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_homeSectionsKey);
    if (raw == null || raw.isEmpty) {
      return List<HomeSectionConfig>.from(defaultHomeSections);
    }
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      final saved = decoded
          .whereType()
          .map((e) => HomeSectionConfig.fromJson(Map<String, dynamic>.from(e)))
          .where((s) => s.id.isNotEmpty)
          .toList();

      // Ensure any newly introduced default sections are appended
      final existingIds = saved.map((e) => e.id).toSet();
      for (final def in defaultHomeSections) {
        if (!existingIds.contains(def.id)) {
          saved.add(def);
        }
      }
      return saved;
    } catch (_) {
      return List<HomeSectionConfig>.from(defaultHomeSections);
    }
  }

  static Future<void> saveHomeSections(List<HomeSectionConfig> sections) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _homeSectionsKey,
      jsonEncode(sections.map((s) => s.toJson()).toList()),
    );
  }

  static Future<void> resetHomeSections() async {
    await saveHomeSections(defaultHomeSections);
  }

  // ---------------- CONTINUE WATCHING / PROGRESS ----------------

  static Future _loadProgressMap() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_watchProgressKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final result = <String, WatchProgressItem>{};
      decoded.forEach((k, v) {
        if (v is Map<String, dynamic>) {
          result[k] = WatchProgressItem.fromJson(v);
        }
      });
      return result;
    } catch (_) {
      return {};
    }
  }

  static Future<void> saveWatchProgress(WatchProgressItem item) async {
    final map = await _loadProgressMap();

    // Auto-clear once watched past 95% (for items longer than 60s)
    if (item.durationSec > 60 && item.progressRatio >= 0.95) {
      map.remove(item.id);
    } else if (item.positionSec >= 10) {
      map[item.id] = item;
    }

    // Keep latest 60 items max
    if (map.length > 60) {
      final sorted = map.values.toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      map
        ..clear()
        ..addEntries(sorted.take(60).map((e) => MapEntry(e.id, e)));
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _watchProgressKey,
      jsonEncode(map.map((k, v) => MapEntry(k, v.toJson()))),
    );
  }

  static Future<WatchProgressItem?> getWatchProgress(String id) async {
    final map = await _loadProgressMap();
    return map[id];
  }

  static Future<List<WatchProgressItem>> getContinueWatching({String? type}) async {
    final map = await _loadProgressMap();
    final list = map.values.where((item) {
      if (type != null && item.type != type) return false;
      return item.positionSec >= 10;
    }).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  static Future<void> removeWatchProgress(String id) async {
    final map = await _loadProgressMap();
    if (map.remove(id) != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _watchProgressKey,
        jsonEncode(map.map((k, v) => MapEntry(k, v.toJson()))),
      );
    }
  }

  // ---------------- TOP 10 WATCHED CHANNELS ----------------

  static Future<void> recordChannelWatch({
    required String name,
    required String url,
    String logo = '',
    String group = '',
  }) async {
    if (url.trim().isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_topChannelsKey);
    final Map<String, WatchedChannelStat> map = {};

    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        decoded.forEach((k, v) {
          if (v is Map<String, dynamic>) {
            map[k] = WatchedChannelStat.fromJson(v);
          }
        });
      } catch (_) {}
    }

    final prev = map[url];
    map[url] = WatchedChannelStat(
      name: name,
      url: url,
      logo: logo.isNotEmpty ? logo : (prev?.logo ?? ''),
      group: group.isNotEmpty ? group : (prev?.group ?? ''),
      count: (prev?.count ?? 0) + 1,
      lastWatched: DateTime.now().millisecondsSinceEpoch,
    );

    await prefs.setString(
      _topChannelsKey,
      jsonEncode(map.map((k, v) => MapEntry(k, v.toJson()))),
    );
  }

  static Future<List<WatchedChannelStat>> getTopChannels({int limit = 10}) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_topChannelsKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final items = decoded.values
          .whereType()
          .map((e) => WatchedChannelStat.fromJson(Map<String, dynamic>.from(e)))
          .toList()
        ..sort((a, b) {
          final byCount = b.count.compareTo(a.count);
          return byCount != 0 ? byCount : b.lastWatched.compareTo(a.lastWatched);
        });
      return items.take(limit).toList();
    } catch (_) {
      return [];
    }
  }

  // ---------------- GLOBAL SEARCH HISTORY ----------------

  static Future<List<String>> getSearchHistory() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_searchHistoryKey) ?? [];
  }

  static Future<void> addSearchQuery(String query) async {
    final clean = query.trim();
    if (clean.length < 2) return;
    final prefs = await SharedPreferences.getInstance();
    final list = List<String>.from(prefs.getStringList(_searchHistoryKey) ?? []);
    list.removeWhere((q) => q.toLowerCase() == clean.toLowerCase());
    list.insert(0, clean);
    if (list.length > 15) list.removeRange(15, list.length);
    await prefs.setStringList(_searchHistoryKey, list);
  }

  static Future<void> removeSearchQuery(String query) async {
    final prefs = await SharedPreferences.getInstance();
    final list = List<String>.from(prefs.getStringList(_searchHistoryKey) ?? []);
    list.removeWhere((q) => q.toLowerCase() == query.toLowerCase());
    await prefs.setStringList(_searchHistoryKey, list);
  }

  static Future<void> clearSearchHistory() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_searchHistoryKey);
  }

  // ---------------- TMDB API KEY ----------------

  static Future<String> getTmdbApiKey() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getString(_tmdbApiKey) ?? '').trim();
  }

  static Future<void> setTmdbApiKey(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tmdbApiKey, key.trim());
  }
}
