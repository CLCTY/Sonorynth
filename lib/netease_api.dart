import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'models.dart';
import 'lyrics_parser.dart';
import 'netease_local_api.dart';
import 'qqmusic_lyrics.dart';

String decodeTtmlBytes(List<int> bytes) {
  if (bytes.isEmpty) return '';
  if (bytes.length >= 2 && bytes[0] == 0xff && bytes[1] == 0xfe) {
    final units = <int>[];
    for (var index = 2; index + 1 < bytes.length; index += 2) {
      units.add(bytes[index] | (bytes[index + 1] << 8));
    }
    return String.fromCharCodes(units).replaceFirst('\ufeff', '');
  }
  if (bytes.length >= 2 && bytes[0] == 0xfe && bytes[1] == 0xff) {
    final units = <int>[];
    for (var index = 2; index + 1 < bytes.length; index += 2) {
      units.add((bytes[index] << 8) | bytes[index + 1]);
    }
    return String.fromCharCodes(units).replaceFirst('\ufeff', '');
  }
  return utf8.decode(bytes, allowMalformed: false).replaceFirst('\ufeff', '');
}

String extractTtmlDocument(String source) {
  var text = source.trim();
  if (text.startsWith('{')) {
    try {
      final json = jsonDecode(text);
      if (json is Map<String, dynamic>) {
        dynamic candidate = json['ttml'] ?? json['content'] ?? json['data'];
        if (candidate is Map<String, dynamic>) {
          candidate = candidate['ttml'] ?? candidate['content'];
        }
        if (candidate is String) text = candidate.trim();
      }
    } catch (_) {
      return '';
    }
  }
  final start = text.indexOf(RegExp(r'<tt(?:\s|>)'));
  final end = text.lastIndexOf('</tt>');
  if (start < 0 || end < start) return '';
  return text.substring(start, end + 5);
}

class QrLoginSession {
  const QrLoginSession({required this.key, required this.url});
  final String key;
  final String url;
}

class QrLoginResult {
  const QrLoginResult(this.code, this.message, {this.cookie});
  final int code;
  final String message;
  final String? cookie;
}

class LyricsPayload {
  const LyricsPayload({
    this.lrc = '',
    this.translation = '',
    this.yrc = '',
    this.ttml = '',
    this.qrc = '',
    this.yrcTranslation = '',
    this.romaji = '',
    this.yrcRomaji = '',
    this.sourceOrder = const [],
    this.preferWordSynced = true,
    this.manual = false,
  });
  final String lrc;
  final String translation;
  final String yrc;
  final String ttml;
  final String qrc;
  final String yrcTranslation;
  final String romaji;
  final String yrcRomaji;
  final List<String> sourceOrder;
  final bool preferWordSynced;
  final bool manual;

  bool get isWordSynced =>
      ttml.trim().isNotEmpty || yrc.trim().isNotEmpty || qrc.trim().isNotEmpty;
  bool get hasLyrics =>
      lrc.trim().isNotEmpty ||
      ttml.trim().isNotEmpty ||
      yrc.trim().isNotEmpty ||
      qrc.trim().isNotEmpty;

  LyricsPayload withSelectionMetadata({
    List<String>? sourceOrder,
    bool? preferWordSynced,
    bool? manual,
  }) => LyricsPayload(
    lrc: lrc,
    translation: translation,
    yrc: yrc,
    ttml: ttml,
    qrc: qrc,
    yrcTranslation: yrcTranslation,
    romaji: romaji,
    yrcRomaji: yrcRomaji,
    sourceOrder: sourceOrder ?? this.sourceOrder,
    preferWordSynced: preferWordSynced ?? this.preferWordSynced,
    manual: manual ?? this.manual,
  );

  Map<String, dynamic> toJson() => {
    'lrc': lrc,
    'translation': translation,
    'yrc': yrc,
    'ttml': ttml,
    'qrc': qrc,
    if (yrcTranslation.isNotEmpty) 'yrcTranslation': yrcTranslation,
    if (romaji.isNotEmpty) 'romaji': romaji,
    if (yrcRomaji.isNotEmpty) 'yrcRomaji': yrcRomaji,
    if (sourceOrder.isNotEmpty) 'sourceOrder': sourceOrder,
    if (!preferWordSynced) 'preferWordSynced': preferWordSynced,
    if (manual) 'manual': manual,
  };

  factory LyricsPayload.fromJson(Map<String, dynamic> json) => LyricsPayload(
    lrc: '${json['lrc'] ?? ''}',
    translation: '${json['translation'] ?? ''}',
    yrc: '${json['yrc'] ?? ''}',
    ttml: '${json['ttml'] ?? ''}',
    qrc: '${json['qrc'] ?? ''}',
    yrcTranslation: '${json['yrcTranslation'] ?? ''}',
    romaji: '${json['romaji'] ?? ''}',
    yrcRomaji: '${json['yrcRomaji'] ?? ''}',
    sourceOrder: (json['sourceOrder'] as List<dynamic>? ?? const [])
        .map((item) => '$item')
        .toList(),
    preferWordSynced: json['preferWordSynced'] as bool? ?? true,
    manual: json['manual'] as bool? ?? false,
  );
}

enum LyricSource {
  amll('amll', 'AMLL TTML DB'),
  netease('netease', '网易云音乐'),
  qq('qq', 'QQ音乐');

  const LyricSource(this.id, this.label);
  final String id;
  final String label;
}

({bool usable, bool wordSynced}) _analyzeLyricsPayload(LyricsPayload payload) {
  var usable = false;
  var wordSynced = false;

  void inspect(List<LyricLine> parsed) {
    if (parsed.isEmpty) return;
    final hasWords = parsed.any(
      (line) =>
          line.words.any((word) => word.end > word.start) ||
          line.backgroundWords.any((word) => word.end > word.start),
    );
    final isInstrumental = LyricsParser.containsInstrumentalPlaceholder(parsed);
    final cleaned = LyricsParser.withoutCredits(parsed);
    if (cleaned.isNotEmpty) {
      usable = true;
      if (hasWords) wordSynced = true;
    } else if (isInstrumental) {
      usable = true;
    }
  }

  try {
    if (payload.ttml.trim().isNotEmpty) {
      inspect(LyricsParser.parseTtml(payload.ttml));
    }
  } catch (_) {}
  try {
    if (payload.qrc.trim().isNotEmpty) {
      inspect(LyricsParser.parseQrc(payload.qrc, translation: payload.translation));
    }
  } catch (_) {}
  try {
    if (payload.yrc.trim().isNotEmpty) {
      inspect(
        LyricsParser.parseYrc(
          payload.yrc,
          translation: payload.yrcTranslation.isNotEmpty
              ? payload.yrcTranslation
              : payload.translation,
          romaji: payload.yrcRomaji.isNotEmpty
              ? payload.yrcRomaji
              : payload.romaji,
        ),
      );
    }
  } catch (_) {}
  try {
    if (payload.lrc.trim().isNotEmpty) {
      inspect(
        LyricsParser.parse(
          payload.lrc,
          translation: payload.translation,
          romaji: payload.romaji,
        ),
      );
    }
  } catch (_) {}

  return (usable: usable, wordSynced: wordSynced);
}

class LyricChoice {
  const LyricChoice({
    required this.track,
    required this.payload,
    this.source = '网易云音乐',
    this.sourceType = LyricSource.netease,
  });
  final Track track;
  final LyricsPayload payload;
  final String source;
  final LyricSource sourceType;
  bool get isWordSynced => _analyzeLyricsPayload(payload).wordSynced;
}

class NeteaseProfile {
  const NeteaseProfile({
    required this.userId,
    required this.nickname,
    this.avatarUrl = '',
  });
  final String userId;
  final String nickname;
  final String avatarUrl;
}

/// In-app NetEase client. Requests are encrypted and sent from the Android
/// process directly; no separately deployed API server is required.
class NeteaseApi {
  NeteaseApi({
    NeteaseLocalApi? local,
    QqMusicLyrics? qqLyrics,
    Future<String> Function(String id)? amllFetcher,
  }) : local = local ?? NeteaseLocalApi(),
       _qqLyrics = qqLyrics ?? QqMusicLyrics(),
       _amllFetcher = amllFetcher;
  final NeteaseLocalApi local;
  final QqMusicLyrics _qqLyrics;
  final Future<String> Function(String id)? _amllFetcher;

  bool get hasAuthenticatedSession => local.session.isAuthenticated;

  Future<void> initialize() => local.initialize();

  Future<List<Track>> search(String keyword, {int limit = 30}) async {
    final data = await local.request('/api/cloudsearch/pc', {
      's': keyword,
      'type': 1,
      'limit': limit,
      'offset': 0,
      'total': true,
    });
    final result = data['result'] as Map<String, dynamic>? ?? const {};
    return _tracks(result['songs']);
  }

  Future<List<String>> hotSearch() async {
    final data = await local.request('/api/search/hot', const {'type': 1111});
    final result = data['result'] as Map<String, dynamic>? ?? const {};
    return ((result['hots'] ?? []) as List<dynamic>)
        .map((item) => '${(item as Map<String, dynamic>)['first'] ?? ''}')
        .where((value) => value.isNotEmpty)
        .take(12)
        .toList();
  }

  Future<List<Track>> personalizedSongs() async {
    if (hasAuthenticatedSession) {
      try {
        final daily = await local.request(
          '/api/v3/discovery/recommend/songs',
          const {},
          mode: NeteaseCryptoMode.weapi,
        );
        final value = daily['data'] as Map<String, dynamic>?;
        final tracks = _tracks(value?['dailySongs']);
        if (tracks.isNotEmpty) return tracks;
      } catch (_) {
        // Public recommendation below remains available if session expired.
      }
    }
    final data = await local.request('/api/personalized/newsong', {
      'limit': 20,
      'areaId': 0,
    }, mode: NeteaseCryptoMode.weapi);
    final result = data['result'] as List<dynamic>?;
    if (result != null && result.isNotEmpty) {
      final songs = result
          .map((item) => (item as Map<String, dynamic>)['song'] ?? item)
          .toList();
      final tracks = _tracks(songs);
      if (tracks.isNotEmpty) return tracks;
    }
    return const [];
  }

  Future<List<Track>> newSongs({int limit = 16}) async {
    try {
      final data = await local.request('/api/v1/discovery/new/songs', {
        'areaId': 0,
        'limit': limit,
      }, mode: NeteaseCryptoMode.weapi);
      final list = data['data'] as List<dynamic>?;
      if (list != null && list.isNotEmpty) {
        final tracks = _tracks(list);
        if (tracks.isNotEmpty) {
          return limit > 0 ? tracks.take(limit).toList() : tracks;
        }
      }
    } catch (_) {}
    final fallback = await local.request('/api/personalized/newsong', {
      'limit': limit,
      'areaId': 0,
    }, mode: NeteaseCryptoMode.weapi);
    final result = fallback['result'] as List<dynamic>?;
    if (result != null && result.isNotEmpty) {
      final songs = result
          .map((item) => (item as Map<String, dynamic>)['song'] ?? item)
          .toList();
      final tracks = _tracks(songs);
      if (tracks.isNotEmpty) {
        return limit > 0 ? tracks.take(limit).toList() : tracks;
      }
    }
    return const [];
  }

  /// Fetches fresh discovery tracks from NetEase Personal FM (`/api/v1/radio/get`)
  /// and Similar Songs (`/api/v1/discovery/simiSong`) for roaming discovery.
  Future<List<Track>> personalFmAndSimi({
    List<String> seedTrackIds = const [],
  }) async {
    final results = <Track>[];
    final seen = <String>{};
    void addAll(Iterable<Track> items) {
      for (final t in items) {
        if (t.id.isNotEmpty && seen.add(t.id)) {
          results.add(t);
        }
      }
    }

    // 1. Personal FM (returns unlistened songs tailored to user taste)
    try {
      final fm = await local.request(
        '/api/v1/radio/get',
        const {},
        mode: NeteaseCryptoMode.weapi,
      );
      final data = fm['data'] as List<dynamic>?;
      if (data != null && data.isNotEmpty) {
        addAll(_tracks(data));
      }
    } catch (_) {}

    // 2. Similar Songs based on up to 2 seed tracks
    for (final seedId in seedTrackIds.take(2)) {
      if (seedId.isEmpty || seedId.startsWith('local-')) continue;
      try {
        final simi = await local.request('/api/v1/discovery/simiSong', {
          'songid': seedId,
          'limit': 20,
          'offset': 0,
        }, mode: NeteaseCryptoMode.weapi);
        final songs = simi['songs'] as List<dynamic>?;
        if (songs != null && songs.isNotEmpty) {
          addAll(_tracks(songs));
        }
      } catch (_) {}
    }

    return results;
  }

  Future<List<MusicPlaylist>> recommendedPlaylists({int limit = 12}) async {
    if (hasAuthenticatedSession) {
      try {
        final data = await local.request(
          '/api/v1/discovery/recommend/resource',
          const {},
          mode: NeteaseCryptoMode.weapi,
        );
        final values = _playlists(data['recommend']);
        if (values.isNotEmpty) return values;
      } catch (_) {}
    }
    final data = await local.request('/api/personalized/playlist', {
      'limit': limit,
      'total': true,
      'n': 1000,
    }, mode: NeteaseCryptoMode.weapi);
    return _playlists(data['result']);
  }

  Future<List<MusicPlaylist>> categoryPlaylists({
    String cat = '全部',
    int limit = 20,
  }) async {
    try {
      final data = await local.request('/api/playlist/list', {
        'cat': cat,
        'order': 'hot',
        'limit': limit,
        'offset': 0,
        'total': true,
      }, mode: NeteaseCryptoMode.weapi);
      final playlists = _playlists(data['playlists']);
      if (playlists.isNotEmpty) return playlists;
    } catch (_) {}
    return const [];
  }

  Future<List<MusicPlaylist>> topLists({int limit = 8}) async {
    final data = await local.request(
      '/api/toplist',
      const {},
      mode: NeteaseCryptoMode.api,
    );
    final list = _playlists(data['list']);
    return limit > 0 ? list.take(limit).toList() : list;
  }

  Future<NeteaseProfile?> account() async {
    final data = await local.request(
      '/api/w/nuser/account/get',
      const {},
      mode: NeteaseCryptoMode.weapi,
    );
    final root = data['data'] as Map<String, dynamic>? ?? data;
    final profile = root['profile'] as Map<String, dynamic>?;
    final account = root['account'] as Map<String, dynamic>?;
    final id = profile?['userId'] ?? account?['id'];
    if (id == null) return null;
    return NeteaseProfile(
      userId: '$id',
      nickname: '${profile?['nickname'] ?? '网易云用户'}',
      avatarUrl: '${profile?['avatarUrl'] ?? ''}',
    );
  }

  Future<List<MusicPlaylist>> userPlaylists(String userId) async {
    final data = await local.request('/api/user/playlist', {
      'uid': userId,
      'limit': 1000,
      'offset': 0,
      'includeVideo': true,
    }, mode: NeteaseCryptoMode.weapi);
    return _playlists(data['playlist']);
  }

  Future<MusicPlaylist?> createPlaylist(String name) async {
    final data = await local.request('/api/playlist/create', {
      'name': name,
      'privacy': 0,
    }, mode: NeteaseCryptoMode.weapi);
    final playlist = data['playlist'] as Map<String, dynamic>?;
    return playlist == null ? null : MusicPlaylist.fromNetease(playlist);
  }

  Future<bool> addTracks(String playlistId, List<String> trackIds) async {
    final data = await local.request('/api/playlist/manipulate/tracks', {
      'op': 'add',
      'pid': playlistId,
      'trackIds': jsonEncode(trackIds),
      'imme': 'true',
    });
    return data['code'] == 200;
  }

  Future<MusicPlaylist> playlistDetail(String id) async {
    final data = await local.request('/api/v6/playlist/detail', {
      'id': id,
      'n': 100000,
      's': 8,
      // The request header already has a unique requestId; this field also
      // prevents intermediary/CDN reuse of a recently fetched playlist body.
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
    final playlist = data['playlist'] as Map<String, dynamic>? ?? const {};
    var tracks = _tracks(playlist['tracks']);
    final ids = ((playlist['trackIds'] ?? []) as List<dynamic>)
        .map((item) {
          if (item is Map<String, dynamic>) return '${item['id'] ?? ''}';
          if (item is Map) return '${item['id'] ?? ''}';
          return '$item';
        })
        .where((id) => id.isNotEmpty && id != 'null')
        .toSet()
        .toList();
    if (ids.isNotEmpty) {
      final loaded = <Track>[];
      for (var offset = 0; offset < ids.length; offset += 300) {
        final batch = ids.sublist(offset, min(offset + 300, ids.length));
        final detail = await local.request('/api/v3/song/detail', {
          'c': jsonEncode(
            batch.map((id) => {'id': int.tryParse(id) ?? id}).toList(),
          ),
        });
        loaded.addAll(_tracks(detail['songs']));
      }
      if (loaded.isNotEmpty) {
        final byId = {for (final track in loaded) track.id: track};
        final embeddedById = {for (final track in tracks) track.id: track};
        // Preserve playlist order. If song/detail omits a restricted item,
        // retain its embedded metadata instead of shifting every later row.
        tracks = ids
            .map((id) => byId[id] ?? embeddedById[id])
            .whereType<Track>()
            .toList();
      }
    }
    return MusicPlaylist.fromNetease(playlist, tracks: tracks);
  }

  Future<String?> songUrl(String id, AudioQuality quality) async {
    final data = await local.request('/api/song/enhance/player/url/v1', {
      'ids': '[$id]',
      'level': quality.apiValue,
      'encodeType': 'flac',
    });
    final list = (data['data'] ?? []) as List<dynamic>;
    if (list.isEmpty) return null;
    final item = list.first as Map<String, dynamic>;
    if (item['freeTrialInfo'] != null) return null;
    final url = item['url'] as String?;
    if (item['code'] != 200 || url == null || url.isEmpty) return null;
    return url;
  }

  Future<LyricsPayload> lyrics(
    String id, {
    Track? track,
    bool includeQqFallback = true,
    List<LyricSource> sourceOrder = LyricSource.values,
    bool preferWordSynced = true,
  }) async {
    final normalizedOrder = <LyricSource>[
      for (final source in sourceOrder) source,
      for (final source in LyricSource.values)
        if (!sourceOrder.contains(source)) source,
    ].where((source) => includeQqFallback || source != LyricSource.qq).toList();
    final orderIds = normalizedOrder.map((source) => source.id).toList();

    Future<String?>? resolvedIdFuture;
    String normalizeText(String text) => text
        .toLowerCase()
        .replaceAll(RegExp(r'[(（][^)）]*[)）]'), '')
        .replaceAll(RegExp(r'[\s\p{P}\p{S}]+', unicode: true), '');

    Future<String?> resolveNeteaseId() {
      if (RegExp(r'^\d+$').hasMatch(id)) return Future.value(id);
      if (track == null) return Future.value(null);
      return resolvedIdFuture ??= () async {
        try {
          final matches = await search(
            '${track.title} ${track.artist}'.trim(),
            limit: 8,
          );
          if (matches.isEmpty) return null;
          final targetTitle = normalizeText(track.title);
          final targetArtist = normalizeText(track.artist);
          final targetSeconds = track.duration.inSeconds;
          Track? best;
          var bestScore = -1;
          for (final candidate in matches) {
            final candTitle = normalizeText(candidate.title);
            final candArtist = normalizeText(candidate.artist);
            final titleMatch =
                targetTitle.isNotEmpty &&
                (candTitle == targetTitle ||
                    candTitle.contains(targetTitle) ||
                    targetTitle.contains(candTitle));
            if (!titleMatch && matches.length > 1) continue;
            final artistMatch =
                targetArtist.isEmpty ||
                candArtist == targetArtist ||
                candArtist.contains(targetArtist) ||
                targetArtist.contains(candArtist);
            final candSeconds = candidate.duration.inSeconds;
            final delta = (targetSeconds - candSeconds).abs();
            if (targetSeconds > 0 && candSeconds > 0 && delta > 25 && matches.length > 1) {
              continue;
            }
            final score =
                (candTitle == targetTitle ? 100 : (titleMatch ? 40 : 0)) +
                (candArtist == targetArtist ? 80 : (artistMatch ? 30 : 0)) +
                (targetSeconds > 0 && candSeconds > 0
                    ? max<int>(0, 25 - delta)
                    : 0);
            if (score > bestScore) {
              bestScore = score;
              best = candidate;
            }
          }
          return (best ?? matches.first).id;
        } catch (_) {
          // A third-party catalog item can still match QQ by title and artist.
        }
        return null;
      }();
    }

    Future<QqLyricCandidate?>? resolvedQqMatchFuture;
    Future<QqLyricCandidate?> resolveQqMatch() {
      if (track == null) return Future.value(null);
      return resolvedQqMatchFuture ??= () async {
        try {
          return await _qqLyrics.bestMatch(track);
        } catch (_) {
          return null;
        }
      }();
    }

    Future<LyricsPayload?> fetchForSource(LyricSource source) async {
      switch (source) {
        case LyricSource.amll:
          final songId = await resolveNeteaseId();
          var ttml = songId != null && songId.isNotEmpty
              ? await _amllLyrics(songId)
              : '';
          if (ttml.isEmpty && track != null && includeQqFallback) {
            final qqMatch = await resolveQqMatch();
            if (qqMatch != null) {
              ttml = await _amllLyrics(
                '${qqMatch.songId}',
                directory: 'qq-lyrics',
              );
            }
          }
          if (ttml.isEmpty) return null;
          return LyricsPayload(
            ttml: ttml,
            sourceOrder: orderIds,
            preferWordSynced: preferWordSynced,
          );
        case LyricSource.netease:
          final songId = await resolveNeteaseId();
          if (songId == null || songId.isEmpty) return null;
          final payload = await _neteaseLyrics(songId);
          return payload.withSelectionMetadata(
            sourceOrder: orderIds,
            preferWordSynced: preferWordSynced,
          );
        case LyricSource.qq:
          if (track == null) return null;
          final qq = await _bestQqLyrics(track, prematched: await resolveQqMatch());
          return qq?.withSelectionMetadata(
            sourceOrder: orderIds,
            preferWordSynced: preferWordSynced,
          );
      }
    }

    LyricsPayload? fallback;
    for (final source in normalizedOrder) {
      final candidate = await fetchForSource(source);
      if (candidate == null || !candidate.hasLyrics) continue;
      final inspection = _analyzeLyricsPayload(candidate);
      if (!inspection.usable) continue;
      fallback ??= candidate;
      if (!preferWordSynced || inspection.wordSynced) {
        return candidate;
      }
    }
    return fallback ??
        LyricsPayload(
          sourceOrder: orderIds,
          preferWordSynced: preferWordSynced,
        );
  }

  Future<LyricsPayload> _neteaseLyrics(String id) async {
    Map<String, dynamic> data = const {};
    try {
      data = await local.request('/api/song/lyric/v1', {
        'id': id,
        'cp': false,
        'tv': -1,
        'lv': -1,
        'rv': -1,
        'kv': -1,
        'yv': -1,
        'ytv': -1,
        'yrv': -1,
      });
    } catch (_) {
      // AMLL and QQ remain available when the platform lyric API fails.
    }
    String value(String key) =>
        ((data[key] as Map<String, dynamic>?)?['lyric'] ?? '').toString();
    return LyricsPayload(
      lrc: value('lrc'),
      translation: value('tlyric'),
      yrc: value('yrc'),
      yrcTranslation: value('ytlrc'),
      romaji: value('romalrc'),
      yrcRomaji: value('yromalrc'),
    );
  }

  Future<LyricsPayload?> _bestQqLyrics(
    Track track, {
    QqLyricCandidate? prematched,
  }) async {
    try {
      final match = prematched ?? await _qqLyrics.bestMatch(track);
      if (match == null) return null;
      final result = await _qqLyrics.lyrics(match);
      if (!result.isNotEmpty) return null;
      return LyricsPayload(
        qrc: result.qrc,
        lrc: result.lrc,
        translation: result.translation,
      );
    } catch (_) {
      // QQ lyrics are optional when existing sources cannot resolve a song.
      return null;
    }
  }

  Future<String> _amllLyrics(
    String id, {
    String directory = 'ncm-lyrics',
  }) async {
    if (_amllFetcher != null) {
      if (directory != 'ncm-lyrics') return '';
      return _amllFetcher(id);
    }
    final encoded = Uri.encodeComponent(id);
    final urls = <String>[
      'https://amll-ttml-db.gbclstudio.cn/$directory/$encoded.ttml',
      'https://amlldb.bikonoo.com/$directory/$encoded.ttml',
    ];
    for (final url in urls) {
      try {
        final response = await http
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 3));
        if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
          final document = extractTtmlDocument(
            decodeTtmlBytes(response.bodyBytes),
          );
          if (document.isNotEmpty) return document;
        }
      } catch (_) {
        // Continue to the next community mirror.
      }
    }
    return '';
  }

  Future<List<LyricChoice>> searchLyrics(
    String keyword, {
    int limit = 8,
    Track? preferredTrack,
  }) async {
    List<Track> searched = const [];
    try {
      searched = await search(keyword, limit: limit);
      if (searched.isEmpty) {
        final cleaned = QqMusicLyrics.cleanSearchQuery(keyword);
        if (cleaned.isNotEmpty && cleaned != keyword.trim()) {
          searched = await search(cleaned, limit: limit);
        }
      }
    } catch (_) {
      // The preferred track and QQ search remain available.
    }
    final tracks = <Track>[
      if (preferredTrack != null && preferredTrack.id.isNotEmpty)
        preferredTrack,
      ...searched.where((track) => track.id != preferredTrack?.id),
    ];
    final choicesFuture = Future.wait(
      tracks.map((track) async {
        try {
          if (!RegExp(r'^\d+$').hasMatch(track.id)) {
            return <LyricChoice>[];
          }
          final ttmlFuture = _amllLyrics(track.id);
          final neteaseFuture = _neteaseLyrics(track.id);
          final ttml = await ttmlFuture;
          final netease = await neteaseFuture;
          return [
            if (ttml.isNotEmpty)
              LyricChoice(
                track: track,
                payload: LyricsPayload(ttml: ttml),
                source: LyricSource.amll.label,
                sourceType: LyricSource.amll,
              ),
            if (netease.lrc.isNotEmpty || netease.yrc.isNotEmpty)
              LyricChoice(
                track: track,
                payload: LyricsPayload(
                  lrc: netease.lrc,
                  yrc: netease.yrc,
                  translation: netease.translation,
                  yrcTranslation: netease.yrcTranslation,
                  romaji: netease.romaji,
                  yrcRomaji: netease.yrcRomaji,
                ),
                source: LyricSource.netease.label,
                sourceType: LyricSource.netease,
              ),
          ];
        } catch (_) {
          return <LyricChoice>[];
        }
      }),
    );
    final qqFuture = _searchQqLyrics(keyword, limit: limit);
    final grouped = await choicesFuture;
    final qq = await qqFuture;
    return [...grouped.expand((choices) => choices), ...qq];
  }

  Future<List<LyricChoice>> _searchQqLyrics(
    String keyword, {
    int limit = 8,
  }) async {
    try {
      final candidates = await _qqLyrics.search(keyword, limit: limit);
      final choices = await Future.wait(
        candidates.map((candidate) async {
          try {
            final lyricFuture = _qqLyrics.lyrics(candidate);
            final amllFuture = _amllLyrics(
              '${candidate.songId}',
              directory: 'qq-lyrics',
            );
            final result = await lyricFuture;
            final amllTtml = await amllFuture;
            return <LyricChoice>[
              if (amllTtml.isNotEmpty)
                LyricChoice(
                  track: candidate.track,
                  payload: LyricsPayload(ttml: amllTtml),
                  source: '${LyricSource.amll.label} (QQ)',
                  sourceType: LyricSource.amll,
                ),
              if (result.isNotEmpty)
                LyricChoice(
                  track: candidate.track,
                  payload: LyricsPayload(
                    qrc: result.qrc,
                    lrc: result.lrc,
                    translation: result.translation,
                  ),
                  source: result.qrc.isNotEmpty ? 'QQ音乐 QRC' : 'QQ音乐 LRC',
                  sourceType: LyricSource.qq,
                ),
            ];
          } catch (_) {
            return const <LyricChoice>[];
          }
        }),
      );
      return choices.expand((items) => items).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<QrLoginSession> createQrLogin() async {
    final data = await local.request('/api/login/qrcode/unikey', {'type': 3});
    final key =
        '${data['unikey'] ?? (data['data'] as Map<String, dynamic>?)?['unikey'] ?? ''}';
    if (key.isEmpty) throw const NeteaseRequestException('二维码 key 获取失败');
    return QrLoginSession(
      key: key,
      url: 'https://music.163.com/login?codekey=$key',
    );
  }

  Future<QrLoginResult> checkQr(String key) async {
    final data = await local.request('/api/login/qrcode/client/login', {
      'key': key,
      'type': 3,
    });
    final code = data['code'] as int? ?? 801;
    final cookie = data['cookie'] as String?;
    if (cookie != null && cookie.isNotEmpty) {
      await local.session.mergeCookieString(cookie);
    }
    return QrLoginResult(code, switch (code) {
      800 => '二维码已过期',
      801 => '等待扫码',
      802 => '已扫码，请在手机上确认',
      803 => '登录成功',
      _ => '${data['message'] ?? '状态 $code'}',
    }, cookie: cookie);
  }

  Future<void> sendPhoneCaptcha(
    String phone, {
    String countryCode = '86',
  }) async {
    final data = await local.request('/api/sms/captcha/sent', {
      'cellphone': phone,
      'ctcode': countryCode,
      'secrete': 'music_middleuser_pclogin',
    }, mode: NeteaseCryptoMode.weapi);
    if (data['code'] != 200) {
      throw NeteaseRequestException(
        '${data['message'] ?? data['msg'] ?? '验证码发送失败'}',
        code: int.tryParse('${data['code'] ?? ''}'),
        body: data,
      );
    }
  }

  Future<void> loginWithPhoneCaptcha(
    String phone,
    String captcha, {
    String countryCode = '86',
  }) async {
    final verification = await local.request('/api/sms/captcha/verify', {
      'cellphone': phone,
      'ctcode': countryCode,
      'captcha': captcha,
    }, mode: NeteaseCryptoMode.weapi);
    if (verification['code'] != 200) {
      throw NeteaseRequestException(
        '${verification['message'] ?? verification['msg'] ?? '验证码校验失败'}',
        code: int.tryParse('${verification['code'] ?? ''}'),
        body: verification,
      );
    }
    final data = await local.request('/api/w/login/cellphone', {
      'type': '1',
      'https': 'true',
      'phone': phone,
      'countrycode': countryCode,
      'captcha': captcha,
      'remember': 'true',
      'secureCaptcha': '',
    }, mode: NeteaseCryptoMode.weapi);
    final cookie = '${data['cookie'] ?? ''}';
    if (cookie.isNotEmpty) await local.session.mergeCookieString(cookie);
    if (data['code'] != 200 || !local.session.isAuthenticated) {
      throw NeteaseRequestException(
        '${data['message'] ?? data['msg'] ?? '手机号登录失败'}',
        code: int.tryParse('${data['code'] ?? ''}'),
        body: data,
      );
    }
  }

  Future<void> importCookie(String cookie) =>
      local.session.mergeCookieString(cookie);

  Future<void> logout() => local.session.clear();

  Future<bool> like(String id, bool value) async {
    final data = await local.request('/api/song/like', {
      'trackId': id,
      'like': value,
      'time': 3,
    }, mode: NeteaseCryptoMode.weapi);
    return data['code'] == 200;
  }

  Future<Set<String>> likedIds(String userId) async {
    final data = await local.request('/api/song/like/get', {
      'uid': userId,
    }, mode: NeteaseCryptoMode.weapi);
    return ((data['ids'] ?? []) as List<dynamic>).map((id) => '$id').toSet();
  }

  Future<List<Track>> listeningHistory(String userId) async {
    final data = await local.request('/api/v1/play/record', {
      'uid': userId,
      'type': 1,
    }, mode: NeteaseCryptoMode.weapi);
    final entries =
        (data['weekData'] ?? data['allData'] ?? []) as List<dynamic>;
    return entries.map((entry) {
      final item = entry as Map<String, dynamic>;
      return Track.fromNetease(item['song'] as Map<String, dynamic>);
    }).toList();
  }

  static List<Track> _tracks(dynamic value) => ((value ?? []) as List<dynamic>)
      .map((item) => Track.fromNetease(item as Map<String, dynamic>))
      .toList();

  static List<MusicPlaylist> _playlists(dynamic value) =>
      ((value ?? []) as List<dynamic>)
          .map(
            (item) => MusicPlaylist.fromNetease(item as Map<String, dynamic>),
          )
          .toList();
}

abstract interface class AuthorizedSourceAdapter {
  Future<Uri?> resolve(Track track, AudioQuality quality);
}

abstract interface class RejectableSourceAdapter {
  void reject(Track track, AudioQuality quality, Uri uri);
}

class NeteaseOfficialAdapter implements AuthorizedSourceAdapter {
  NeteaseOfficialAdapter(this.api);
  final NeteaseApi api;
  @override
  Future<Uri?> resolve(Track track, AudioQuality quality) async {
    if (track.audioUrl != null) return Uri.tryParse(track.audioUrl!);
    if (track.id.isEmpty) return null;
    final value = await api.songUrl(track.id, quality);
    return value == null ? null : Uri.tryParse(value);
  }
}

/// Adapter for a source service the user owns or is authorized to access.
class UserEndpointAdapter implements AuthorizedSourceAdapter {
  UserEndpointAdapter(this.endpoint);
  final String endpoint;
  @override
  Future<Uri?> resolve(Track track, AudioQuality quality) async {
    if (endpoint.trim().isEmpty) return null;
    final uri = Uri.parse(endpoint).replace(
      queryParameters: {
        'id': track.id,
        'quality': quality.apiValue,
        'title': track.title,
        'artist': track.artist,
        'album': track.album,
      },
    );
    final response = await http.get(uri).timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) return null;
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return Uri.tryParse('${data['url'] ?? ''}');
  }
}

class SourceResolver {
  SourceResolver(this.adapters);
  final List<AuthorizedSourceAdapter> adapters;
  final Map<String, _ResolvedSource> _cache = {};
  final Map<String, Future<Uri?>> _pending = {};
  final Map<String, Set<String>> _rejected = {};
  final Map<String, AuthorizedSourceAdapter> _lastAdapter = {};
  final Map<String, Set<AuthorizedSourceAdapter>> _rejectedAdapters = {};

  Future<Uri?> resolve(Track track, AudioQuality quality) async {
    final key = '${track.id}:${quality.name}';
    final cached = _cache[key];
    if (cached != null &&
        DateTime.now().isBefore(cached.expiresAt) &&
        !(_rejected[key]?.contains(cached.uri.toString()) ?? false)) {
      return cached.uri;
    }
    final existing = _pending[key];
    if (existing != null) return existing;
    final request = _resolveFresh(track, quality);
    _pending[key] = request;
    try {
      final uri = await request;
      if (uri != null) {
        _cache[key] = _ResolvedSource(
          uri,
          DateTime.now().add(const Duration(minutes: 8)),
        );
      }
      return uri;
    } finally {
      _pending.remove(key);
    }
  }

  Future<Uri?> _resolveFresh(Track track, AudioQuality quality) async {
    final key = '${track.id}:${quality.name}';
    for (final adapter in adapters) {
      if (_rejectedAdapters[key]?.contains(adapter) ?? false) continue;
      try {
        final uri = await adapter.resolve(track, quality);
        if (uri != null &&
            uri.hasScheme &&
            !(_rejected[key]?.contains(uri.toString()) ?? false)) {
          _lastAdapter[key] = adapter;
          return uri;
        }
      } catch (_) {
        // Continue through the authorized source chain.
      }
    }
    return null;
  }

  Future<void> prefetch(Track track, AudioQuality quality) async {
    await resolve(track, quality);
  }

  void invalidate(Track track, AudioQuality quality) {
    _cache.remove('${track.id}:${quality.name}');
  }

  void reject(Track track, AudioQuality quality, Uri uri) {
    final key = '${track.id}:${quality.name}';
    _cache.remove(key);
    (_rejected[key] ??= <String>{}).add(uri.toString());
    final adapter = _lastAdapter[key];
    if (adapter is RejectableSourceAdapter) {
      final rejectable = adapter as RejectableSourceAdapter;
      rejectable.reject(track, quality, uri);
    } else if (adapter != null) {
      (_rejectedAdapters[key] ??= <AuthorizedSourceAdapter>{}).add(adapter);
    }
  }
}

class _ResolvedSource {
  const _ResolvedSource(this.uri, this.expiresAt);
  final Uri uri;
  final DateTime expiresAt;
}
