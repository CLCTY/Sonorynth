import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'models.dart';
import 'qq_qrc_decoder.dart';

class QqLyricResult {
  const QqLyricResult({this.qrc = '', this.lrc = '', this.translation = ''});
  final String qrc;
  final String lrc;
  final String translation;

  bool get isNotEmpty => qrc.isNotEmpty || lrc.isNotEmpty;
}

class QqLyricCandidate {
  const QqLyricCandidate(this.track, this.songId);
  final Track track;
  final int songId;
}

/// Anonymous QQ Music lyric lookup. Audio still comes from the current source.
class QqMusicLyrics {
  static final _endpoint = Uri.parse('https://u.y.qq.com/cgi-bin/musicu.fcg');

  static String _base64(String text) => base64Encode(utf8.encode(text));

  static String cleanSearchQuery(String text) => text
      .replaceAll(RegExp(r'[(（\[【][^)）\]】]*[)）\]】]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  Future<Map<String, dynamic>> _request(
    String module,
    String method,
    Map<String, Object> param, {
    bool desktopSearch = false,
  }) async {
    final comm = desktopSearch
        ? const <String, Object>{'ct': '19', 'cv': '1859', 'uin': '0'}
        : const <String, Object>{
            'ct': 11,
            'cv': 14090008,
            'v': 14090008,
            'chid': '10003505',
            'os_ver': '15',
            'phonetype': '24122RKC7C',
            'tmeAppID': 'qqmusic',
            'nettype': 'NETWORK_WIFI',
            'udid': '0',
            'OpenUDID': '0',
            'QIMEI36': '0',
            'uin': '0',
          };
    final response = await http
        .post(
          _endpoint,
          headers: {
            'Content-Type': 'application/json',
            'User-Agent': desktopSearch
                ? 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36'
                : 'QQMusic 14090008(android 15)',
            'Referer': 'https://y.qq.com',
            'Cookie': 'tmeLoginType=-1;',
          },
          body: jsonEncode({
            'comm': comm,
            'request': {'module': module, 'method': method, 'param': param},
          }),
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) {
      throw StateError('QQ lyric HTTP ${response.statusCode}');
    }
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    if (body is! Map || body['code'] != 0) {
      throw const FormatException('QQ lyric response rejected');
    }
    final request = body['request'];
    if (request is! Map || request['code'] != 0 || request['data'] is! Map) {
      throw const FormatException('QQ lyric request rejected');
    }
    return Map<String, dynamic>.from(request['data'] as Map);
  }

  Future<List<QqLyricCandidate>> _searchOnce(
    String query, {
    required int limit,
  }) async {
    final data = await _request(
      'music.search.SearchCgiService',
      'DoSearchForQQMusicDesktop',
      {
        'grp': 1,
        'num_per_page': limit.clamp(1, 20),
        'page_num': 1,
        'query': query,
        'search_type': 0,
      },
      desktopSearch: true,
    );
    final body = data['body'];
    final songContainer = body is Map ? body['song'] : null;
    final songs = songContainer is Map && songContainer['list'] is List
        ? songContainer['list']
        : (body is Map ? body['item_song'] : null);
    if (songs is! List) return const [];
    return songs
        .whereType<Map>()
        .map((song) {
          final id = song['id'];
          final singer = song['singer'];
          final artist = singer is List
              ? singer
                    .whereType<Map>()
                    .map((s) => '${s['name'] ?? ''}')
                    .where((name) => name.isNotEmpty)
                    .join(' / ')
              : '';
          final album = song['album'];
          final seconds = song['interval'];
          final rawTitle = '${song['title'] ?? song['name'] ?? ''}'.trim();
          final track = Track(
            id: 'qq:$id',
            title: rawTitle,
            artist: artist,
            album: album is Map ? '${album['name'] ?? ''}' : '',
            coverUrl: '',
            duration: Duration(seconds: seconds is num ? seconds.round() : 0),
          );
          return QqLyricCandidate(track, id is num ? id.toInt() : 0);
        })
        .where(
          (candidate) =>
              candidate.songId > 0 && candidate.track.title.isNotEmpty,
        )
        .toList();
  }

  Future<List<QqLyricCandidate>> search(String keyword, {int limit = 5}) async {
    final query = keyword.trim();
    if (query.isEmpty) return const [];
    final first = await _searchOnce(query, limit: limit);
    if (first.isNotEmpty) return first;
    final cleaned = cleanSearchQuery(query);
    if (cleaned.isEmpty || cleaned == query) return const [];
    return _searchOnce(cleaned, limit: limit);
  }

  static String _normal(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'[(（\[【][^)）\]】]*[)）\]】]'), '')
      .replaceAll(RegExp(r'[\s\p{P}\p{S}]+', unicode: true), '');

  static List<String> _artistTokens(String artist) => artist
      .split(RegExp(r'\s*(?:/|,|、|&|feat\.?|ft\.?)\s*', caseSensitive: false))
      .map(_normal)
      .where((token) => token.isNotEmpty)
      .toList();

  static final _editionMarker = RegExp(
    r'(live|现场|演唱会|dj|remix|伴奏|纯音乐|instrumental|翻唱|cover|变速|slowed|sped\s*up)',
    caseSensitive: false,
  );

  static QqLyricCandidate? pickBestCandidate(
    Track track,
    List<QqLyricCandidate> candidates,
  ) {
    final title = _normal(track.title);
    if (title.isEmpty) return null;
    final artistTokens = _artistTokens(track.artist);
    final artistJoined = _normal(track.artist);
    final targetHasEdition = _editionMarker.hasMatch(track.title);
    final seconds = track.duration.inSeconds;

    QqLyricCandidate? best;
    var bestScore = -1;
    for (final candidate in candidates) {
      final otherTitle = _normal(candidate.track.title);
      if (otherTitle.isEmpty) continue;
      final exactTitle = otherTitle == title;
      final containsTitle =
          !exactTitle &&
          min(otherTitle.length, title.length) >= 2 &&
          (otherTitle.contains(title) || title.contains(otherTitle));
      if (!exactTitle && !containsTitle) continue;

      final candHasEdition = _editionMarker.hasMatch(candidate.track.title);
      if (candHasEdition && !targetHasEdition) continue;

      final otherArtistJoined = _normal(candidate.track.artist);
      final otherArtistTokens = _artistTokens(candidate.track.artist);
      final exactArtist =
          artistJoined.isNotEmpty && otherArtistJoined == artistJoined;
      final tokenArtistMatch =
          artistTokens.isEmpty ||
          artistTokens.any(
            (token) => otherArtistTokens.any(
              (other) =>
                  other == token ||
                  other.contains(token) ||
                  token.contains(other),
            ),
          );

      final candSeconds = candidate.track.duration.inSeconds;
      final hasBothDurations = seconds > 0 && candSeconds > 0;
      final delta = hasBothDurations ? (seconds - candSeconds).abs() : 0;
      if (hasBothDurations && delta > 20) continue;

      // Allow exact title + tight duration match even when artist script/alias
      // differs (e.g. Simplified vs Traditional Chinese or JP vs EN artist name).
      final durationFallback = exactTitle && hasBothDurations && delta <= 8;
      if (!tokenArtistMatch && !durationFallback) continue;

      final score =
          (exactTitle ? 120 : 50) +
          (exactArtist
              ? 100
              : tokenArtistMatch
              ? 65
              : 15) +
          (hasBothDurations ? max<int>(0, 20 - delta) : 0);
      if (score > bestScore) {
        bestScore = score;
        best = candidate;
      }
    }
    return best;
  }

  /// Reject weak fuzzy matches so unrelated songs never silently replace lyrics.
  Future<QqLyricCandidate?> bestMatch(Track track) async {
    final primaryQuery = '${track.title} ${track.artist}'.trim();
    final candidates = await search(primaryQuery, limit: 10);
    final match = pickBestCandidate(track, candidates);
    if (match != null) return match;

    final cleanedTitle = cleanSearchQuery(track.title);
    final firstArtist = track.artist
        .split(RegExp(r'\s*(?:/|,|、|&)\s*'))
        .first
        .trim();
    final fallbackQuery = '$cleanedTitle $firstArtist'.trim();
    if (fallbackQuery.isEmpty || fallbackQuery == primaryQuery) return null;
    final fallbackCandidates = await search(fallbackQuery, limit: 10);
    return pickBestCandidate(track, fallbackCandidates);
  }

  Future<QqLyricResult> lyrics(QqLyricCandidate candidate) async {
    final track = candidate.track;
    final param = <String, Object>{
      'albumName': _base64(track.album),
      'crypt': 1,
      'ct': 19,
      'cv': 2111,
      'interval': track.duration.inSeconds,
      'lrc_t': 0,
      'qrc': 1,
      'qrc_t': 0,
      'roma': 1,
      'roma_t': 0,
      'singerName': _base64(track.artist),
      'songID': candidate.songId,
      'songName': _base64(track.title),
      'trans': 1,
      'trans_t': 0,
      'type': 0,
    };
    const module = 'music.musichallSong.PlayLyricInfo';
    const method = 'GetPlayLyricInfo';
    final data = await _request(module, method, param);
    String decode(dynamic value) {
      if (value is! String || value.isEmpty) return '';
      try {
        return QqQrcDecoder.decodeHex(value);
      } catch (_) {
        return '';
      }
    }

    final main = decode(data['lyric']);
    final qrcTimestamp = data['qrc_t'];
    final hasQrc =
        (qrcTimestamp is num && qrcTimestamp != 0) ||
        (qrcTimestamp is String &&
            qrcTimestamp.isNotEmpty &&
            qrcTimestamp != '0');
    final qrc = hasQrc ? main : '';
    var lrc = hasQrc ? '' : main;
    if (qrc.isNotEmpty && lrc.isEmpty) {
      try {
        final plain = await _request(module, method, {
          ...param,
          'qrc': 0,
          'qrc_t': 0,
          'roma': 0,
        });
        lrc = decode(plain['lyric']);
      } catch (_) {
        // Word-synced QRC remains usable when its plain fallback fails.
      }
    }
    return QqLyricResult(
      qrc: qrc,
      lrc: lrc,
      translation: decode(data['trans']),
    );
  }
}
