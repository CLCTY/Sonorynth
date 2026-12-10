import 'dart:async';
import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sonorynth/app_state.dart';
import 'package:sonorynth/audio_handler.dart';
import 'package:sonorynth/models.dart';
import 'package:sonorynth/netease_api.dart';
import 'package:sonorynth/netease_local_api.dart';
import 'package:sonorynth/qqmusic_lyrics.dart';
import 'package:sonorynth/ui.dart';

class _FakeAudioPlayer extends Fake implements AudioPlayer {
  final StreamController<Duration> positionController =
      StreamController<Duration>.broadcast();
  final StreamController<PlayerState> playerStateController =
      StreamController<PlayerState>.broadcast();
  final StreamController<Duration?> durationController =
      StreamController<Duration?>.broadcast();

  Duration currentPosition = Duration.zero;
  Duration? currentDuration = const Duration(minutes: 3);
  bool isPlaying = false;
  AudioSource? _audioSource;
  int positionReads = 0;

  @override
  Stream<Duration> get positionStream => positionController.stream;

  @override
  Stream<PlayerState> get playerStateStream => playerStateController.stream;

  @override
  Stream<Duration?> get durationStream => durationController.stream;

  @override
  Duration get position {
    positionReads++;
    return currentPosition;
  }

  @override
  Duration? get duration => currentDuration;

  @override
  bool get playing => isPlaying;

  @override
  AudioSource? get audioSource => _audioSource;

  @override
  Future<Duration?> setAudioSource(
    AudioSource audioSource, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    _audioSource = audioSource;
    currentPosition = initialPosition ?? Duration.zero;
    return currentDuration;
  }

  @override
  Future<void> stop() async {
    isPlaying = false;
  }

  @override
  Future<void> play() async {
    isPlaying = true;
    playerStateController.add(PlayerState(true, ProcessingState.ready));
  }

  @override
  Future<void> pause() async {
    isPlaying = false;
    playerStateController.add(PlayerState(false, ProcessingState.ready));
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    if (position == null) return;
    currentPosition = position;
    positionController.add(position);
  }

  @override
  Future<void> dispose() async {
    await positionController.close();
    await playerStateController.close();
    await durationController.close();
  }
}

class _FakeAudioHandler extends Fake implements MelodyAudioHandler {
  _FakeAudioHandler(this._player);

  final _FakeAudioPlayer _player;

  @override
  AudioPlayer get player => _player;

  @override
  void publishQueue(List<MediaItem> items, int index) {}

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();
}

class _FakeSession extends Fake implements NeteaseSession {
  @override
  bool get isAuthenticated => false;
}

class _FakeLocalApi extends Fake implements NeteaseLocalApi {
  _FakeLocalApi({this.lyricPayload});

  @override
  final NeteaseSession session = _FakeSession();

  final Map<String, dynamic>? lyricPayload;
  bool failNetwork = false;
  int requestCount = 0;
  final List<String> requestedPaths = [];

  @override
  Future<Map<String, dynamic>> request(
    String apiPath,
    Map<String, dynamic> data, {
    NeteaseCryptoMode mode = NeteaseCryptoMode.eapi,
  }) async {
    requestCount++;
    requestedPaths.add(apiPath);
    if (failNetwork) {
      throw StateError('offline');
    }
    if (apiPath == '/api/song/lyric/v1' && lyricPayload != null) {
      return lyricPayload!;
    }
    return switch (apiPath) {
      '/api/w/nuser/account/get' => const {},
      '/api/personalized/newsong' => const {
        'result': [
          {
            'song': {
              'id': 9001,
              'name': 'FreshSong',
              'ar': [
                {'name': 'Artist'},
              ],
              'al': {'name': 'Album', 'picUrl': ''},
              'dt': 180000,
            },
          },
        ],
      },
      '/api/v1/discovery/new/songs' => const {'data': []},
      '/api/personalized/playlist' => const {'result': []},
      '/api/toplist' => const {'list': []},
      '/api/search/hot' => const {
        'result': {
          'hots': [
            {'first': 'RefreshedHot'},
          ],
        },
      },
      '/api/song/lyric/v1' => const {
        'yrc': {'lyric': '[0,2000](0,1000,0)新(1000,1000,0)词'},
      },
      _ => const {},
    };
  }
}

class _EmptyQqLyrics extends Fake implements QqMusicLyrics {
  @override
  Future<QqLyricCandidate?> bestMatch(Track track) async => null;
}

class _FixedSource implements AuthorizedSourceAdapter {
  const _FixedSource(this.uri);

  final Uri uri;

  @override
  Future<Uri?> resolve(Track track, AudioQuality quality) async => uri;
}

class _LyricTickerState extends ChangeNotifier implements MelodyState {
  _LyricTickerState(this._player);

  final _FakeAudioPlayer _player;

  @override
  AudioPlayer get player => _player;

  @override
  late ValueNotifier<PlaybackTimeline> playbackTimeline = ValueNotifier(
    const PlaybackTimeline(
      position: Duration(seconds: 1),
      duration: Duration(minutes: 3),
    ),
  );

  @override
  Duration get duration => const Duration(minutes: 3);

  @override
  Duration get position => _player.currentPosition;

  @override
  bool playing = true;

  @override
  bool loadingLyrics = false;

  @override
  bool instrumentalLyrics = false;

  @override
  List<LyricLine> lyrics = const [];

  @override
  bool get preparingPlayback => false;

  @override
  bool get searchingLyrics => false;

  @override
  bool get gradientPlayerBackground => false;

  @override
  bool get singleColorPlayerBackground => false;

  @override
  bool get efficientRendering => true;

  @override
  bool get lyricLazyKaraokeMount => false;

  @override
  bool get lyricBlur => false;

  @override
  bool get karaokeLyrics => true;

  @override
  bool get showTranslation => false;

  @override
  bool get showRuby => false;

  @override
  bool get uiElementAnimations => true;

  @override
  bool get dynamicColor => false;

  @override
  bool get floatingNavigationBar => false;

  @override
  int get lyricDelayMs => 0;

  @override
  int lyricFrameRate = 30;

  @override
  double get lyricScrollMass => 1.0;

  @override
  double get lyricScrollStiffness => 210.0;

  @override
  double get lyricScrollDamping => 25.0;

  @override
  LyricScrollPreset get lyricScrollPreset => LyricScrollPreset.balanced;

  @override
  CoverColorStyle get coverColorStyle => CoverColorStyle.analogous;

  @override
  LyricHighlightStyle get lyricHighlightStyle =>
      LyricHighlightStyle.albumAdaptive;

  @override
  List<LyricSource> get lyricSourceOrder => LyricSource.values.toList();

  @override
  String get lyricSourceOrderLabel => 'AMLL TTML DB › 网易云音乐 › QQ音乐';

  @override
  String get fontWeightLabel => '轻盈';

  @override
  int get lyricDockHideDelaySeconds => 5;

  @override
  FontWeight get normalWeight => FontWeight.w300;

  @override
  FontWeight get emphasisWeight => FontWeight.w600;

  @override
  List<Color> get coverPalette => const [Colors.blue];

  @override
  List<Color> get flowPalette => const [Colors.blue];

  @override
  List<LyricChoice> get lyricChoices => const [];

  @override
  String get lyricChoicesTrackId => '';

  @override
  bool get hasCachedCurrentLyrics => false;

  @override
  Track get current => const Track(
    id: '100',
    title: 'Track',
    artist: 'Artist',
    album: 'Album',
    coverUrl: '',
    duration: Duration(minutes: 3),
  );

  @override
  bool isLiked(Track track) => false;

  @override
  Future<void> loadLyrics([Track? source, bool force = false]) async {}

  @override
  void dispose() {
    playbackTimeline.dispose();
    super.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Track _track(String id, String title) => Track(
  id: id,
  title: title,
  artist: 'Artist',
  album: 'Album',
  coverUrl: '',
  duration: const Duration(minutes: 3),
);

Future<void> _flushAsyncWork() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(const Duration(milliseconds: 20));
  await Future<void>.delayed(Duration.zero);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Persistence & refresh power optimizations', () {
    test(
      'track switch writes only changed playback slices and leaves lyricCache/collections untouched unless lyrics change',
      () async {
        final fakeNow = DateTime(2026, 1, 15, 12, 0);
        final track1 = _track('101', 'First');
        final track2 = _track('102', 'Second');
        final track3 = _track('103', 'Third');
        final playlist = MusicPlaylist(
          id: 'local-1',
          name: 'LocalMix',
          coverUrl: '',
          tracks: [track1, track2],
        );
        final cachedLyrics = {
          '101': const LyricsPayload(
            yrc: '[0,2000](0,1000,0)一(1000,1000,0)句',
            sourceOrder: ['amll', 'netease', 'qq'],
            preferWordSynced: true,
          ).toJson(),
          '102': const LyricsPayload(
            yrc: '[0,2000](0,1000,0)二(1000,1000,0)句',
            sourceOrder: ['amll', 'netease', 'qq'],
            preferWordSynced: true,
          ).toJson(),
        };
        SharedPreferences.setMockInitialValues({
          'staticCoverBackgroundMigrationV1': true,
          'dailyCacheDate': '2026-01-15',
          'playlists': jsonEncode([playlist.toJson()]),
          'recommendations': jsonEncode([track1.toJson()]),
          'hotSearches': jsonEncode(['seed']),
          'lyricCacheVersion': 6,
          'lyricCache': jsonEncode(cachedLyrics),
        });

        final writes = <String>[];
        final fakeLocal = _FakeLocalApi();
        final api = NeteaseApi(
          local: fakeLocal,
          qqLyrics: _EmptyQqLyrics(),
          amllFetcher: (_) async => '',
        );
        final handler = _FakeAudioHandler(_FakeAudioPlayer());
        final state = MelodyState(
          handler,
          api: api,
          now: () => fakeNow,
          onPrefWrite: writes.add,
        );
        addTearDown(state.dispose);

        await state.initialize();
        state.sources = SourceResolver([
          _FixedSource(Uri.parse('https://example.test/audio.flac')),
        ]);
        await state.playTrack(track1, from: [track1, track2]);
        await _flushAsyncWork();
        writes.clear();

        // Switch within the same queue with cached lyrics and new position.
        await state.playTrack(
          track2,
          from: state.queue,
          startAt: const Duration(milliseconds: 500),
        );
        await _flushAsyncWork();

        expect(
          writes,
          containsAll(<String>[
            'currentTrack',
            'currentPositionMs',
            'recent',
            'stats',
          ]),
        );
        expect(writes, isNot(contains('lyricCache')));
        expect(writes, isNot(contains('lyricCacheVersion')));
        expect(writes, isNot(contains('playlists')));
        expect(writes, isNot(contains('recommendations')));
        expect(writes, isNot(contains('newReleases')));
        expect(writes, isNot(contains('recommendedPlaylists')));
        expect(writes, isNot(contains('topLists')));
        expect(writes, isNot(contains('hotSearches')));
        expect(writes, isNot(contains('cloudPlaylists')));
        expect(writes, isNot(contains('accountCache')));
        expect(writes, isNot(contains('playQueue')));
        expect(fakeLocal.requestCount, 0);

        writes.clear();
        // Switch to uncached track3 with a changed queue -> queue + lyricCache write once.
        await state.playTrack(track3, from: [track1, track2, track3]);
        await _flushAsyncWork();

        expect(
          writes,
          containsAll(<String>[
            'currentTrack',
            'playQueue',
            'lyricCache',
            'lyricCacheVersion',
          ]),
        );
        expect(writes, isNot(contains('playlists')));
        expect(writes, isNot(contains('recommendations')));

        final prefs = await SharedPreferences.getInstance();
        final storedCurrent = Track.fromJson(
          jsonDecode(prefs.getString('currentTrack')!) as Map<String, dynamic>,
        );
        expect(storedCurrent.id, '103');
        final storedQueue =
            (jsonDecode(prefs.getString('playQueue')!) as List<dynamic>)
                .map((e) => Track.fromJson(e as Map<String, dynamic>).id)
                .toList();
        expect(storedQueue, ['101', '102', '103']);
        final storedLyrics =
            jsonDecode(prefs.getString('lyricCache')!) as Map<String, dynamic>;
        expect(storedLyrics.keys, contains('103'));
      },
    );

    test(
      'failed automatic daily refresh applies exponential backoff and manual refresh resets it',
      () async {
        var fakeNow = DateTime(2026, 1, 1, 12, 0);
        final seedTrack = _track('201', 'SeedRecommendation');
        SharedPreferences.setMockInitialValues({
          'staticCoverBackgroundMigrationV1': true,
          'dailyCacheDate': '2026-01-01',
          'recommendations': jsonEncode([seedTrack.toJson()]),
          'hotSearches': jsonEncode(['seed']),
        });

        final fakeLocal = _FakeLocalApi()..failNetwork = true;
        final api = NeteaseApi(
          local: fakeLocal,
          qqLyrics: _EmptyQqLyrics(),
          amllFetcher: (_) async => '',
        );
        final state = MelodyState(
          _FakeAudioHandler(_FakeAudioPlayer()),
          api: api,
          now: () => fakeNow,
        );
        addTearDown(state.dispose);

        await state.initialize();
        expect(fakeLocal.requestCount, 0);

        // Next day: stale cache triggers attempt #1 and fails -> +2m backoff.
        fakeNow = DateTime(2026, 1, 2, 10, 0);
        await state.debugRunPeriodicMaintenanceTick();
        expect(state.debugDailyRefreshFailureCount, 1);
        expect(
          state.debugNextDailyRefreshRetryAt,
          DateTime(2026, 1, 2, 10, 2),
        );
        expect(state.recommendations.map((t) => t.id), ['201']);
        final afterFirstFailureRequests = fakeLocal.requestCount;
        expect(afterFirstFailureRequests, greaterThan(0));

        // 20s maintenance ticks before retry deadline must issue 0 requests.
        for (final elapsed in [
          const Duration(seconds: 20),
          const Duration(seconds: 40),
          const Duration(minutes: 1, seconds: 59),
        ]) {
          fakeNow = DateTime(2026, 1, 2, 10, 0).add(elapsed);
          await state.debugRunPeriodicMaintenanceTick();
        }
        expect(fakeLocal.requestCount, afterFirstFailureRequests);

        // Failure #2 at 10:02 -> +4m backoff (10:06).
        fakeNow = DateTime(2026, 1, 2, 10, 2);
        await state.debugRunPeriodicMaintenanceTick();
        expect(state.debugDailyRefreshFailureCount, 2);
        expect(
          state.debugNextDailyRefreshRetryAt,
          DateTime(2026, 1, 2, 10, 6),
        );
        expect(fakeLocal.requestCount, greaterThan(afterFirstFailureRequests));

        // Failure #3 at 10:06 -> +8m backoff (10:14).
        fakeNow = DateTime(2026, 1, 2, 10, 6);
        await state.debugRunPeriodicMaintenanceTick();
        expect(state.debugDailyRefreshFailureCount, 3);
        expect(
          state.debugNextDailyRefreshRetryAt,
          DateTime(2026, 1, 2, 10, 14),
        );

        // Manual refresh bypasses remaining backoff and resets state on success.
        fakeLocal.failNetwork = false;
        fakeNow = DateTime(2026, 1, 2, 10, 7);
        await state.refreshAll();
        await _flushAsyncWork();

        expect(state.debugDailyRefreshFailureCount, 0);
        expect(state.debugNextDailyRefreshRetryAt, isNull);
        expect(state.recommendations.map((t) => t.id), ['9001']);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('dailyCacheDate'), '2026-01-02');
      },
    );

    test(
      'idle and paused playback checkpoints skip SharedPreferences writes when unchanged',
      () async {
        final fakeNow = DateTime(2026, 1, 15, 12, 0);
        final writes = <String>[];

        // Case A: no current track and empty prefs -> 0 writes on maintenance ticks.
        SharedPreferences.setMockInitialValues({
          'staticCoverBackgroundMigrationV1': true,
          'dailyCacheDate': '2026-01-15',
          'hotSearches': jsonEncode(['seed']),
        });
        final api = NeteaseApi(
          local: _FakeLocalApi(),
          qqLyrics: _EmptyQqLyrics(),
          amllFetcher: (_) async => '',
        );
        final playerA = _FakeAudioPlayer();
        final stateA = MelodyState(
          _FakeAudioHandler(playerA),
          api: api,
          now: () => fakeNow,
          onPrefWrite: writes.add,
        );
        addTearDown(stateA.dispose);
        await stateA.initialize();
        writes.clear();

        for (var i = 0; i < 3; i++) {
          await stateA.debugRunPeriodicMaintenanceTick();
        }
        expect(writes, isEmpty);

        // Case B-D: restored track paused at 15000ms.
        final track = _track('301', 'CheckpointSong');
        SharedPreferences.setMockInitialValues({
          'staticCoverBackgroundMigrationV1': true,
          'dailyCacheDate': '2026-01-15',
          'hotSearches': jsonEncode(['seed']),
          'currentTrack': jsonEncode(track.toJson()),
          'currentPositionMs': 15000,
          'stats': jsonEncode(const ListeningStats().toJson()),
          'lyricCacheVersion': 6,
          'lyricCache': jsonEncode({
            '301': const LyricsPayload(
              yrc: '[0,2000](0,1000,0)歌(1000,1000,0)词',
              sourceOrder: ['amll', 'netease', 'qq'],
              preferWordSynced: true,
            ).toJson(),
          }),
        });
        writes.clear();
        final playerB = _FakeAudioPlayer()..currentPosition = const Duration(milliseconds: 15000);
        final stateB = MelodyState(
          _FakeAudioHandler(playerB),
          api: api,
          now: () => fakeNow,
          onPrefWrite: writes.add,
        );
        addTearDown(stateB.dispose);
        await stateB.initialize();
        await _flushAsyncWork();
        writes.clear();

        // Paused with unchanged position/stats -> 0 writes.
        for (var i = 0; i < 3; i++) {
          await stateB.debugRunPeriodicMaintenanceTick();
        }
        expect(writes, isEmpty);

        // Paused seek changes only currentPositionMs, not stats.
        await playerB.seek(const Duration(milliseconds: 25000));
        await Future<void>.delayed(Duration.zero);
        await stateB.debugRunPeriodicMaintenanceTick();
        expect(writes, ['currentPositionMs']);
        writes.clear();
        await stateB.debugRunPeriodicMaintenanceTick();
        expect(writes, isEmpty);

        // Playing stream delta accumulates listening time -> writes both position and stats.
        await playerB.play();
        playerB.currentPosition = const Duration(milliseconds: 27000);
        playerB.positionController.add(const Duration(milliseconds: 27000));
        await Future<void>.delayed(Duration.zero);
        await stateB.debugRunPeriodicMaintenanceTick();
        expect(writes, ['currentPositionMs', 'stats']);

        // Pausing again returns checkpoints to 0 writes.
        await playerB.pause();
        await Future<void>.delayed(Duration.zero);
        writes.clear();
        await stateB.debugRunPeriodicMaintenanceTick();
        expect(writes, isEmpty);
      },
    );

    test(
      'MelodyState.loadLyrics marks QQ no-lyrics placeholder as instrumental',
      () async {
        final track = _track('401', 'Outer Wilds');
        SharedPreferences.setMockInitialValues({
          'staticCoverBackgroundMigrationV1': true,
          'dailyCacheDate': '2026-01-15',
          'hotSearches': jsonEncode(['seed']),
        });
        final api = NeteaseApi(
          local: _FakeLocalApi(
            lyricPayload: const {
              'lrc': {'lyric': '[00:00.00]此歌曲为没有填词的纯音乐，请您欣赏'},
            },
          ),
          qqLyrics: _EmptyQqLyrics(),
          amllFetcher: (_) async => '',
        );
        final state = MelodyState(
          _FakeAudioHandler(_FakeAudioPlayer()),
          api: api,
          now: () => DateTime(2026, 1, 15, 12, 0),
        );
        addTearDown(state.dispose);
        await state.initialize();
        state.current = track;
        await state.loadLyrics(track);

        expect(state.instrumentalLyrics, isTrue);
        expect(state.lyrics, isEmpty);
      },
    );
  });

  group('LyricsScreen throttled clock', () {
    testWidgets(
      'stops lyric clock on instrumental, loading, and empty lyrics even when playing, and resumes cleanly',
      (tester) async {
        final player = _FakeAudioPlayer()
          ..isPlaying = true
          ..currentPosition = const Duration(milliseconds: 500);
        final state = _LyricTickerState(player)
          ..playing = true
          ..instrumentalLyrics = true
          ..lyrics = const [];
        addTearDown(state.dispose);

        await tester.pumpWidget(
          MelodyScope(
            state: state,
            child: const MaterialApp(home: LyricsScreen()),
          ),
        );

        // 1. Instrumental lyrics: 10 frames of 50ms -> 0 player.position reads.
        player.positionReads = 0;
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(player.positionReads, 0);

        // 2. Loading lyrics: 10 frames of 50ms -> 0 player.position reads.
        state.instrumentalLyrics = false;
        state.loadingLyrics = true;
        state.notifyListeners();
        await tester.pump(const Duration(milliseconds: 50));
        player.positionReads = 0;
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(player.positionReads, 0);

        // 3. Empty lyrics: 10 frames of 50ms -> 0 player.position reads.
        state.loadingLyrics = false;
        state.lyrics = const [];
        state.notifyListeners();
        await tester.pump(const Duration(milliseconds: 50));
        player.positionReads = 0;
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(player.positionReads, 0);

        // 4. Displayable timed lyrics: timer starts and samples player.position.
        state.lyrics = const [
          LyricLine(
            start: Duration(seconds: 0),
            end: Duration(seconds: 3),
            text: 'LineOneText',
            words: [
              LyricWord('LineOne', Duration(seconds: 0), Duration(seconds: 1)),
              LyricWord('Text', Duration(seconds: 1), Duration(seconds: 3)),
            ],
          ),
          LyricLine(
            start: Duration(seconds: 3),
            end: Duration(seconds: 6),
            text: 'LineTwoText',
            words: [
              LyricWord('LineTwo', Duration(seconds: 3), Duration(seconds: 4)),
              LyricWord('Text', Duration(seconds: 4), Duration(seconds: 6)),
            ],
          ),
        ];
        state.notifyListeners();
        await tester.pump();
        final afterAttachReads = player.positionReads;

        player.currentPosition = const Duration(milliseconds: 3500);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(player.positionReads, greaterThan(afterAttachReads + 1));

        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'honors TickerMode(enabled: false) and throttles position polling to lyricFrameRate',
      (tester) async {
        const timedLyrics = [
          LyricLine(
            start: Duration(seconds: 0),
            end: Duration(seconds: 5),
            text: 'ActiveLine',
            words: [
              LyricWord('Active', Duration(seconds: 0), Duration(seconds: 2)),
              LyricWord('Line', Duration(seconds: 2), Duration(seconds: 5)),
            ],
          ),
        ];
        final player = _FakeAudioPlayer()
          ..isPlaying = true
          ..currentPosition = const Duration(milliseconds: 500);
        final state = _LyricTickerState(player)
          ..playing = true
          ..lyricFrameRate = 30
          ..lyrics = timedLyrics;
        addTearDown(state.dispose);

        await tester.pumpWidget(
          MelodyScope(
            state: state,
            child: const MaterialApp(
              home: TickerMode(enabled: false, child: LyricsScreen()),
            ),
          ),
        );

        // Route covered (TickerMode disabled): 0 samples over 500ms.
        player.positionReads = 0;
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(player.positionReads, 0);

        // Route active at 30 FPS: 500ms -> ~15 samples (not 120 FPS / 60 reads).
        await tester.pumpWidget(
          MelodyScope(
            state: state,
            child: const MaterialApp(
              home: TickerMode(enabled: true, child: LyricsScreen()),
            ),
          ),
        );
        player.positionReads = 0;
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(player.positionReads, inInclusiveRange(12, 20));

        // Lowering frame rate to 15 FPS cuts polling roughly in half (~7 samples).
        state.lyricFrameRate = 15;
        state.notifyListeners();
        await tester.pump();
        player.positionReads = 0;
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(player.positionReads, inInclusiveRange(5, 10));

        await tester.pumpWidget(const SizedBox());
      },
    );
  });
}
