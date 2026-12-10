import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:sonorynth/app_state.dart';
import 'package:sonorynth/audio_handler.dart';
import 'package:sonorynth/lyrics_parser.dart';
import 'package:sonorynth/models.dart';
import 'package:sonorynth/netease_api.dart';
import 'package:sonorynth/netease_local_api.dart';
import 'package:sonorynth/qqmusic_lyrics.dart';
import 'package:sonorynth/ui.dart';

class _FakePlayer extends Fake implements AudioPlayer {
  @override
  Duration get position => Duration.zero;

  @override
  bool get playing => false;

  @override
  Future<void> dispose() async {}
}

class _FakeAudioHandler extends Fake implements MelodyAudioHandler {
  @override
  final AudioPlayer player = _FakePlayer();
}

class _FakeLocalApi extends Fake implements NeteaseLocalApi {
  _FakeLocalApi({required this.lyricResponse});

  final Map<String, dynamic> lyricResponse;
  final List<String> requestedIds = [];

  @override
  Future<Map<String, dynamic>> request(
    String apiPath,
    Map<String, dynamic> data, {
    NeteaseCryptoMode mode = NeteaseCryptoMode.eapi,
  }) async {
    if (apiPath == '/api/song/lyric/v1') {
      requestedIds.add('${data['id']}');
      return lyricResponse;
    }
    if (apiPath == '/api/cloudsearch/pc') {
      return {
        'result': {
          'songs': [
            {
              'id': 999999,
              'name': 'SearchMatch',
              'ar': [
                {'name': 'Artist'},
              ],
              'al': {'name': 'Album', 'picUrl': ''},
              'dt': 180000,
            },
          ],
        },
      };
    }
    return const {};
  }
}

class _FakeQqLyrics extends Fake implements QqMusicLyrics {
  _FakeQqLyrics(this.result);

  final QqLyricResult? result;
  int lookupCount = 0;

  @override
  Future<QqLyricCandidate?> bestMatch(Track track) async {
    lookupCount++;
    if (result == null) return null;
    return QqLyricCandidate(track, 1001);
  }

  @override
  Future<QqLyricResult> lyrics(QqLyricCandidate candidate) async =>
      result ?? const QqLyricResult();
}

class _RubyWidgetState extends ChangeNotifier implements MelodyState {
  _RubyWidgetState({required this.lyrics, this.showRuby = true});

  final _FakePlayer _player = _FakePlayer();
  @override
  final ValueNotifier<PlaybackTimeline> playbackTimeline = ValueNotifier(
    const PlaybackTimeline(
      position: Duration(milliseconds: 1200),
      duration: Duration(minutes: 3),
    ),
  );
  @override
  AudioPlayer get player => _player;
  @override
  Duration get duration => const Duration(minutes: 3);
  @override
  Duration get position => playbackTimeline.value.position;
  @override
  bool get playing => true;
  @override
  bool get preparingPlayback => false;
  @override
  bool get loadingLyrics => false;
  @override
  bool get instrumentalLyrics => false;
  @override
  bool karaokeLyrics = true;
  @override
  bool lyricLazyKaraokeMount = false;
  @override
  bool showTranslation = false;
  @override
  bool showRuby;
  @override
  bool get lyricBlur => false;
  @override
  bool gradientPlayerBackground = false;
  @override
  bool singleColorPlayerBackground = false;
  @override
  bool get efficientRendering => true;
  @override
  bool get uiElementAnimations => true;
  @override
  bool get dynamicColor => true;
  @override
  bool get floatingNavigationBar => false;
  @override
  int lyricDelayMs = 0;
  @override
  int get lyricFrameRate => 30;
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
  bool get searchingLyrics => false;
  @override
  List<LyricChoice> get lyricChoices => const [];
  @override
  String get lyricChoicesTrackId => '';
  @override
  bool get hasCachedCurrentLyrics => false;
  @override
  Track get current => const Track(
    id: 'jp1',
    title: '世界が終るまでは',
    artist: 'WANDS',
    album: 'SLAM DUNK',
    coverUrl: '',
  );
  @override
  List<LyricLine> lyrics;

  @override
  Future<void> loadLyrics([Track? source, bool force = false]) async {}

  @override
  Future<void> searchLyrics(String keyword) async {}

  @override
  Future<void> setLyricDelay(int milliseconds) async {
    lyricDelayMs = milliseconds;
    notifyListeners();
  }

  @override
  void setSetting(String key, bool value) {
    if (key == 'showRuby') showRuby = value;
    if (key == 'showTranslation') showTranslation = value;
    if (key == 'karaokeLyrics') karaokeLyrics = value;
    if (key == 'lyricLazyKaraokeMount') lyricLazyKaraokeMount = value;
    if (key == 'gradientPlayerBackground') gradientPlayerBackground = value;
    if (key == 'singleColorPlayerBackground') {
      singleColorPlayerBackground = value;
    }
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('Furigana & QRC [kana:...] alignment', () {
    test('parses QRC [kana:...] across credits, digit runs, and partial words before stripping credits', () {
      const qrc =
          '<QrcInfos><LyricInfo><Lyric_1 LyricType="1" LyricContent="'
          '[1000,1000]世界が終るまでは… ((直到世界尽头) (《灌篮高手》TV动画第２５-４９集片尾曲)) - WANDS(1000,0)\n'
          '[1000,0]词：上杉昇(1000,0)\n'
          '[1000,0]曲(1000,100)：(1100,0)織田哲郎(1100,0)\n'
          '[10000,2000]世(10000,300)界(10300,400)が(10700,200)終る(10900,500)ま(11400,200)で(11600,200)は(11800,200)\n'
          '[kana:1せ1かい1おわ11111111111111111111し1うえ1すぎ1しょう1き(1000,10)ょ(1010,10)く(1020,20)1お1だ1てつ1ろう1せ1かい1おわ]\n'
          '"/></LyricInfo></QrcInfos>';

      final rawLines = LyricsParser.parseQrc(qrc);
      expect(rawLines, hasLength(4));
      expect(rawLines[2].words.first.ruby.single.text, 'きょく');

      final cleaned = LyricsParser.withoutCredits(rawLines);
      expect(cleaned, hasLength(2));
      expect(cleaned[0].words.single.ruby.map((r) => r.text).toList(), [
        'せ',
        'かい',
        'おわ',
      ]);
      final line = cleaned[1];
      expect(line.text, '世界が終るまでは');
      expect(line.words[0].text, '世');
      expect(line.words[0].rubyText, 'せ');
      expect(line.words[1].text, '界');
      expect(line.words[1].rubyText, 'かい');
      expect(line.words[2].ruby, isEmpty);
      expect(line.words[3].text, '終る');
      expect(line.words[3].ruby.single.text, 'おわ');
      expect(line.words[3].ruby.single.startIndex, 0);
      expect(line.words[3].ruby.single.endIndex, 1);
    });

    test('parses multi-word compound kanji ruby spans in QRC', () {
      const qrc =
          '[1000,1200]今(1000,400)日(1400,400)も(1800,400)\n'
          '[kana:2きょう]';
      final lines = LyricsParser.parseQrc(qrc);
      expect(lines.single.words, hasLength(3));
      expect(lines.single.words[0].ruby.single.text, 'きょう');
      expect(lines.single.words[0].ruby.single.wordSpan, 2);
    });

    test('parses AMLL TTML tts:ruby without leaking ruby into base line text', () {
      const ttml =
          '<tt xmlns="http://www.w3.org/ns/ttml" xmlns:tts="http://www.w3.org/ns/ttml#styling">'
          '<body><div>'
          '<p begin="00:01.000" end="00:04.000">'
          '<span tts:ruby="container">'
          '<span tts:ruby="base">世界</span>'
          '<span tts:ruby="textContainer">'
          '<span tts:ruby="text" begin="00:01.000" end="00:01.500">せ</span>'
          '<span tts:ruby="text" begin="00:01.500" end="00:02.000">かい</span>'
          '</span>'
          '</span>'
          '<span begin="00:02.000" end="00:03.000">が</span>'
          '</p>'
          '</div></body></tt>';

      final lines = LyricsParser.parseTtml(ttml);
      expect(lines, hasLength(1));
      expect(lines.single.text, '世界が');
      expect(lines.single.words, hasLength(2));
      expect(lines.single.words[0].text, '世界');
      expect(lines.single.words[0].ruby, hasLength(2));
      expect(lines.single.words[0].ruby[0].text, 'せ');
      expect(lines.single.words[0].ruby[0].startIndex, 0);
      expect(lines.single.words[0].ruby[0].endIndex, 1);
      expect(lines.single.words[0].ruby[1].text, 'かい');
      expect(lines.single.words[0].ruby[1].startIndex, 1);
      expect(lines.single.words[0].ruby[1].endIndex, 2);
      expect(lines.single.words[1].text, 'が');
      expect(lines.single.words[1].ruby, isEmpty);
    });
  });

  group('Interlude detection for QQ QRC & LRC', () {
    test('detects QQ QRC interludes when line container duration stretches to next line', () {
      const qrc =
          '[95072,18978]登(95072,189)山(95261,200)云(98015,238)\n'
          '[114050,3000]下(114050,300)一(114350,300)句(114650,300)';

      final parsed = LyricsParser.parseQrc(qrc);
      expect(parsed.first.end.inMilliseconds, 114050);
      expect(parsed.first.effectiveEnd.inMilliseconds, 98253);
      expect(
        parsed.first.isVocalActiveAt(const Duration(milliseconds: 105000)),
        isFalse,
      );

      final withBreaks = LyricsParser.withInterludes(parsed);
      expect(withBreaks, hasLength(4));
      expect(withBreaks[0].isInterlude, isTrue);
      expect(withBreaks[2].isInterlude, isTrue);
      expect(withBreaks[2].start.inMilliseconds, 98253);
      expect(withBreaks[2].end.inMilliseconds, 114050);
    });

    test('uses empty LRC timestamp line as break end for accurate interludes', () {
      const lrc =
          '[00:10.00]First line\n'
          '[00:14.00]\n'
          '[00:25.00]Second line';

      final parsed = LyricsParser.parse(lrc);
      expect(parsed, hasLength(2));
      expect(parsed.first.end, const Duration(seconds: 14));

      final withBreaks = LyricsParser.withInterludes(parsed);
      expect(withBreaks[2].isInterlude, isTrue);
      expect(withBreaks[2].start, const Duration(seconds: 14));
      expect(withBreaks[2].end, const Duration(seconds: 25));
    });
  });

  group('Automatic harmony / background vocal detection', () {
    test('extracts standalone and trailing parenthesized background vocals across QRC, YRC, LRC', () {
      const qrc =
          '[1000,3000]主(1000,500)唱(1500,500)（合(2000,400)声）(2400,400)\n'
          '[4000,2000]（伴(4000,500)唱）(4500,500)';
      final qrcLines = LyricsParser.parseQrc(qrc);
      expect(qrcLines, hasLength(2));
      expect(qrcLines[0].text, '主唱');
      expect(qrcLines[0].backgroundText, '合声');
      expect(qrcLines[0].backgroundWords.map((w) => w.text).join(), '合声');
      expect(qrcLines[1].text, isEmpty);
      expect(qrcLines[1].words, isEmpty);
      expect(qrcLines[1].backgroundText, '伴唱');
      expect(qrcLines[1].backgroundWords.map((w) => w.text).join(), '伴唱');

      const yrc = '[1000,2000](1000,500,0)Lead (1500,500,0)(Ooh)';
      final yrcLines = LyricsParser.parseYrc(yrc);
      expect(yrcLines.single.text, 'Lead');
      expect(yrcLines.single.backgroundText, 'Ooh');

      const lrc = '[00:01.00]今日(きょう)\n[00:05.00]Stay (stay with me)';
      final lrcLines = LyricsParser.parse(lrc);
      expect(lrcLines[0].text, '今日(きょう)');
      expect(lrcLines[0].backgroundText, isNull);
      expect(lrcLines[1].text, 'Stay');
      expect(lrcLines[1].backgroundText, 'stay with me');
    });
  });

  group('Lyric source order priority & caching', () {
    test('NeteaseApi.lyrics strictly follows sourceOrder when multiple word-synced sources exist', () async {
      final track = const Track(
        id: '123456',
        title: '世界が終るまでは',
        artist: 'WANDS',
        album: 'Album',
        coverUrl: '',
      );
      final local = _FakeLocalApi(
        lyricResponse: {
          'lrc': {'lyric': '[00:01.00]网易云原歌词'},
          'yrc': {'lyric': '[1000,1000](1000,500,0)网(1500,500,0)易'},
        },
      );
      final qq = _FakeQqLyrics(
        const QqLyricResult(
          qrc: '[1000,1000]Ｑ(1000,500)Ｑ(1500,500)\n[kana:1き1ゅ]',
          lrc: '[00:01.00]QQ原歌词',
        ),
      );
      const amllTtml =
          '<tt xmlns="http://www.w3.org/ns/ttml">'
          '<body><div><p begin="00:01.000" end="00:02.000">'
          '<span begin="00:01.000" end="00:02.000">AMLL</span>'
          '</p></div></body></tt>';
      var amllCalls = 0;

      final api = NeteaseApi(
        local: local,
        qqLyrics: qq,
        amllFetcher: (_) async {
          amllCalls++;
          return amllTtml;
        },
      );

      final qqFirst = await api.lyrics(
        track.id,
        track: track,
        sourceOrder: const [LyricSource.qq, LyricSource.amll, LyricSource.netease],
      );
      expect(qqFirst.qrc, isNotEmpty);
      expect(qqFirst.ttml, isEmpty);
      expect(qqFirst.yrc, isEmpty);
      expect(qq.lookupCount, 1);
      expect(amllCalls, 0);
      expect(local.requestedIds, isEmpty);

      final neteaseFirst = await api.lyrics(
        track.id,
        track: track,
        sourceOrder: const [LyricSource.netease, LyricSource.qq, LyricSource.amll],
      );
      expect(neteaseFirst.yrc, isNotEmpty);
      expect(neteaseFirst.qrc, isEmpty);
      expect(qq.lookupCount, 1);
      expect(local.requestedIds, ['123456']);

      final amllFirst = await api.lyrics(
        track.id,
        track: track,
        sourceOrder: const [LyricSource.amll, LyricSource.netease, LyricSource.qq],
      );
      expect(amllFirst.ttml, isNotEmpty);
      expect(amllCalls, 1);
    });

    test('NeteaseApi.lyrics falls back to next source for karaoke when #1 only has LRC, or stays #1 when preferWordSynced is false', () async {
      final track = const Track(
        id: '789',
        title: 'Test',
        artist: 'Artist',
        album: '',
        coverUrl: '',
      );
      final local = _FakeLocalApi(
        lyricResponse: {
          'lrc': {'lyric': '[00:01.00]NetEase LRC only'},
        },
      );
      final qq = _FakeQqLyrics(
        const QqLyricResult(
          qrc: '[1000,1000]Q(1000,500)R(1500,500)',
          lrc: '[00:01.00]QQ LRC',
        ),
      );
      final api = NeteaseApi(
        local: local,
        qqLyrics: qq,
        amllFetcher: (_) async => '',
      );

      final wordSynced = await api.lyrics(
        track.id,
        track: track,
        sourceOrder: const [LyricSource.netease, LyricSource.qq, LyricSource.amll],
        preferWordSynced: true,
      );
      expect(wordSynced.qrc, isNotEmpty);

      final lineOrderOnly = await api.lyrics(
        track.id,
        track: track,
        sourceOrder: const [LyricSource.netease, LyricSource.qq, LyricSource.amll],
        preferWordSynced: false,
      );
      expect(lineOrderOnly.lrc, '[00:01.00]NetEase LRC only');
      expect(lineOrderOnly.qrc, isEmpty);
    });

    test('MelodyState.moveLyricSource invalidates stale source-order cache and reloads current track', () async {
      final track = const Track(
        id: '321',
        title: '竹之歌',
        artist: 'Artist',
        album: '',
        coverUrl: '',
      );
      final local = _FakeLocalApi(
        lyricResponse: {
          'yrc': {'lyric': '[1000,1000](1000,500,0)网(1500,500,0)易'},
        },
      );
      final qq = _FakeQqLyrics(
        const QqLyricResult(
          qrc: '[1000,1000]Q(1000,500)Q(1500,500)',
        ),
      );
      final api = NeteaseApi(
        local: local,
        qqLyrics: qq,
        amllFetcher: (_) async =>
            '<tt xmlns="http://www.w3.org/ns/ttml"><body><div>'
            '<p begin="00:01.000" end="00:02.000">'
            '<span begin="00:01.000" end="00:02.000">AMLL词</span>'
            '</p></div></body></tt>',
      );
      final state = MelodyState(_FakeAudioHandler(), api: api)
        ..current = track
        ..lyricSourceOrder = [LyricSource.amll, LyricSource.netease, LyricSource.qq];
      addTearDown(state.dispose);

      await state.loadLyrics(track);
      expect(state.lyrics.map((l) => l.text).join(), 'AMLL词');

      // Move QQ (index 2) to index 0 -> reloads current track automatically.
      state.moveLyricSource(2, 0);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(state.lyricSourceOrder.first, LyricSource.qq);
      expect(state.lyrics.map((l) => l.text).join(), 'QQ');
    });
  });

  group('Furigana UI & settings integration', () {
    testWidgets('LyricsScreen renders furigana in both karaoke and static modes and obeys showRuby toggle', (
      tester,
    ) async {
      final lines = [
        LyricLine(
          start: Duration(milliseconds: 500),
          end: Duration(milliseconds: 2500),
          text: '世界が終る',
          words: [
            LyricWord(
              '世',
              Duration(milliseconds: 500),
              Duration(milliseconds: 900),
              ruby: [LyricRubySpan(text: 'せ', startIndex: 0, endIndex: 1)],
            ),
            LyricWord(
              '界',
              Duration(milliseconds: 900),
              Duration(milliseconds: 1400),
              ruby: [LyricRubySpan(text: 'かい', startIndex: 0, endIndex: 1)],
            ),
            LyricWord(
              'が',
              Duration(milliseconds: 1400),
              Duration(milliseconds: 1700),
            ),
            LyricWord(
              '終る',
              Duration(milliseconds: 1700),
              Duration(milliseconds: 2500),
              ruby: [LyricRubySpan(text: 'おわ', startIndex: 0, endIndex: 1)],
            ),
          ],
        ),
        LyricLine(
          start: Duration(milliseconds: 4000),
          end: Duration(milliseconds: 6000),
          text: '今日',
          words: [
            LyricWord(
              '今',
              Duration(milliseconds: 4000),
              Duration(milliseconds: 5000),
              ruby: [
                LyricRubySpan(
                  text: 'きょう',
                  startIndex: 0,
                  endIndex: 1,
                  wordSpan: 2,
                ),
              ],
            ),
            LyricWord(
              '日',
              Duration(milliseconds: 5000),
              Duration(milliseconds: 6000),
            ),
          ],
        ),
      ];
      final state = _RubyWidgetState(lyrics: lines, showRuby: true);
      addTearDown(state.dispose);

      await tester.pumpWidget(
        MelodyScope(
          state: state,
          child: const MaterialApp(home: LyricsScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('せ'), findsOneWidget);
      expect(find.text('かい'), findsOneWidget);
      expect(find.text('おわ'), findsOneWidget);
      expect(find.text('終'), findsOneWidget);
      expect(find.text('きょう'), findsOneWidget);

      // Static/lazy mode on non-tracked line should still preserve furigana.
      state.setSetting('karaokeLyrics', false);
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('せ'), findsOneWidget);
      expect(find.text('きょう'), findsOneWidget);

      // Turning off showRuby hides all ruby labels.
      state.setSetting('showRuby', false);
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('せ'), findsNothing);
      expect(find.text('かい'), findsNothing);
      expect(find.text('きょう'), findsNothing);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('LyricsScreen renders standalone parenthesized harmony lines without blank lead text', (
      tester,
    ) async {
      final parsed = LyricsParser.parseQrc(
        '[1000,1500]主(1000,700)歌(1700,800)\n'
        '[3000,2000]（和(3000,1000)声）(4000,1000)',
      );
      final state = _RubyWidgetState(lyrics: parsed, showRuby: true);
      addTearDown(state.dispose);

      await tester.pumpWidget(
        MelodyScope(
          state: state,
          child: const MaterialApp(home: LyricsScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('主'), findsOneWidget);
      expect(find.text('和'), findsOneWidget);
      expect(find.text('声'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('LyricsScreen renders plain LRC ruby annotations without breaking static mode', (
      tester,
    ) async {
      final parsed = LyricsParser.parse(
        '[00:15.045]悴んだ心 ふるえる眼差し',
        romaji: '[00:15.045]ka ji ka n da ko ko ro fu ru e ru ma na za shi',
      );
      expect(parsed.single.words, isEmpty);
      expect(parsed.single.hasRuby, isTrue);

      final state = _RubyWidgetState(lyrics: parsed, showRuby: true);
      addTearDown(state.dispose);

      await tester.pumpWidget(
        MelodyScope(
          state: state,
          child: const MaterialApp(home: LyricsScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('かじか'), findsOneWidget);
      expect(find.text('こころ'), findsOneWidget);
      expect(find.text('まなざ'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Lyrics picker sheet stays streamlined and navigates to Settings for deep controls', (
      tester,
    ) async {
      final state = _RubyWidgetState(
        lyrics: const [
          LyricLine(
            start: Duration(seconds: 1),
            end: Duration(seconds: 4),
            text: '世界が終るまでは',
          ),
        ],
      );
      addTearDown(state.dispose);

      await tester.pumpWidget(
        MelodyScope(
          state: state,
          child: const MaterialApp(home: LyricsScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(find.byTooltip('选择歌词'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Core quick controls and matching tools are visible immediately.
      expect(find.text('选择歌词'), findsOneWidget);
      expect(find.text('显示翻译'), findsOneWidget);
      expect(find.text('日语注音'), findsOneWidget);
      expect(find.text('逐字歌词'), findsOneWidget);
      expect(find.text('背景调节'), findsOneWidget);
      expect(find.text('全局歌词延迟'), findsOneWidget);
      expect(find.text('更多设置'), findsOneWidget);

      // Heavy settings belong in SettingsScreen, not duplicated in the picker sheet.
      expect(find.text('换行弹簧'), findsNothing);
      expect(find.text('歌词动画帧率'), findsNothing);
      expect(find.text('歌词高亮风格'), findsNothing);
      expect(find.text('歌词来源排序'), findsNothing);
      expect(find.text('底栏自动隐藏'), findsNothing);
      expect(find.text('逐字按需挂载（省电）'), findsNothing);

      // Background adjustments are accessible via the dedicated chip.
      await tester.tap(find.text('背景调节'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('专辑背景'), findsOneWidget);
      Navigator.of(tester.element(find.text('专辑背景'))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // "更多设置" opens SettingsScreen(section: SettingsSection.lyrics).
      await tester.tap(find.text('更多设置'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('换行弹簧'), findsOneWidget);
      expect(find.text('歌词动画帧率'), findsOneWidget);
      expect(find.text('歌词高亮风格'), findsOneWidget);
      expect(find.text('歌词来源排序'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    });
  });

  group('NetEase lyric source upgrades (ytlrc + yromalrc + romalrc)', () {
    test('parseYrc skips JSON credits, handles trailing punct, and aligns yromalrc + ytlrc', () {
      const yrc =
          '{"t":0,"c":[{"tx":"作词: "},{"tx":"上杉昇"}]}\n'
          '{"t":1000,"c":[{"tx":"作曲: "},{"tx":"織田哲郎"}]}\n'
          '[38290,9250](38290,610,0)大(38900,290,0)都(39190,530,0)会(39720,1570,0)に (41370,690,0)僕(42060,300,0)は(42360,90,0)も(42450,400,0)う(42850,970,0)一(43820,310,0)人(44130,1360,0)で\n'
          '[72500,9880](72500,440,0)世(72940,610,0)界(73550,560,0)が(74110,450,0)終(74560,140,0)る(74700,310,0)ま(75010,230,0)で(75240,1520,0)は\n'
          '[109570,10640](109570,340,0)は(109910,150,0)か(110060,380,0)な(110440,610,0)き(111080,1230,0)想(112310,1660,0)い(113970,510,0)… (114480,180,0)こ(114660,150,0)の(114810,1450,0)Tragedy (116260,3920,0)Night\n'
          '[120210,15070](120210,60,0)そ(120270,60,0)し(120330,380,0)て(121120,3230,0)人(127820,770,0)は (128620,440,0)形(129060,180,0)（(129240,290,0)こ(129530,390,0)た(129920,270,0)え(130190,0,0)）(130190,440,0)を(130630,920,0)求(131550,330,0)め(131880,1250,0)て';
      const ytlrc =
          '[00:38.340]孤身一人 彷徨在大都市\n'
          '[01:12.500]直到世界尽头\n'
          '[01:49.570]渺茫的思念\n'
          '[02:00.210]人们追寻着答案';
      const yromalrc =
          '[00:38.290]da i to ka i ni bo ku wa mo u hi to ri de\n'
          '[01:12.500]se ka i ga o wa ru ma de wa\n'
          '[01:49.570]ha ka na ki o mo i ... ko no Tragedy Night\n'
          '[02:00.210]so shi te hi to wa ka ta chi ko ta e ) wo mo to me te';

      final lines = LyricsParser.parseYrc(
        yrc,
        translation: ytlrc,
        romaji: yromalrc,
      );
      expect(lines, hasLength(4));

      // Line 0: ytlrc matched within +-50ms + compound ruby attached.
      expect(lines[0].translation, '孤身一人 彷徨在大都市');
      expect(lines[0].words[0].ruby.single.text, 'だいとかい');
      expect(lines[0].words[0].ruby.single.wordSpan, 3);
      expect(lines[0].words[4].ruby.single.text, 'ぼく');
      expect(lines[0].words[8].ruby.single.text, 'ひとり');
      expect(lines[0].words[8].ruby.single.wordSpan, 2);

      // Line 1: 世界 + 終る
      expect(lines[1].words[0].ruby.single.text, 'せかい');
      expect(lines[1].words[0].ruby.single.wordSpan, 2);
      expect(lines[1].words[3].ruby.single.text, 'おわ');

      // Line 2: English words Tragedy Night remain valid anchors.
      expect(lines[2].words[4].ruby.single.text, 'おも');

      // Line 3: inline (こたえ) stays intact without breaking surrounding kanji.
      final words3 = lines[3].words;
      final personWord = words3.firstWhere((w) => w.text.startsWith('人'));
      final seekWord = words3.firstWhere((w) => w.text.startsWith('求'));
      expect(personWord.ruby.single.text, 'ひと');
      expect(seekWord.ruby.single.text, 'もと');
    });

    test('parseYrc handles split yromalrc lines, geminates, merged syllables, and ignores mismatched romaji', () {
      const yrc =
          '[440,6290](440,870,0)月(1310,740,0)に(2050,280,0)は(2330,680,0)叢(3010,1170,0)雲 (4180,1140,0)華(5320,270,0)に(5590,190,0)は(5780,530,0)風(6310,420,0)と\n'
          '[17390,1800](17390,470,0)何(17860,150,0)だ(18010,290,0)か(18300,0,0)、(18300,170,0)に(18470,90,0)ん\n'
          '[37840,6550](37840,910,0)刹(38750,930,0)那(39680,50,0)、(39730,540,0)退(40270,380,0)屈(40650,140,0)の(40790,300,0)隙(41090,300,0)間';
      const yromalrc =
          '[00:00.609]tsu ki ni wa mu ra ku mo\n'
          '[00:04.321]ha na ni wa ka ze to\n'
          '[00:17.390]nan da ka 、 ni n\n'
          '[00:37.281]se tsu na ma a ga na i';

      final lines = LyricsParser.parseYrc(yrc, romaji: yromalrc);
      expect(lines, hasLength(3));
      expect(lines[0].words[0].ruby.single.text, 'つき');
      expect(lines[0].words[3].ruby.single.text, 'むらくも');
      expect(lines[0].words[5].ruby.single.text, 'はな');
      expect(lines[0].words[8].ruby.single.text, 'かぜ');
      expect(lines[1].words[0].ruby.single.text, 'なん');
      expect(lines[2].hasRuby, isFalse);
    });

    test('NeteaseApi + MelodyState prefer ytlrc & yromalrc from /api/song/lyric/v1', () async {
      const track = Track(
        id: '27493175',
        title: '世界が終るまでは',
        artist: 'WANDS',
        album: 'SLAM DUNK',
        coverUrl: '',
      );
      final local = _FakeLocalApi(
        lyricResponse: {
          'lrc': {'lyric': '[00:01.00]世界が終るまでは'},
          'tlyric': {'lyric': '[00:37.640]旧时间轴翻译'},
          'yrc': {'lyric': '[38290,2000](38290,500,0)世(38790,500,0)界(39290,500,0)が'},
          'ytlrc': {'lyric': '[00:38.290]新逐字时间轴翻译'},
          'yromalrc': {'lyric': '[00:38.290]se ka i ga'},
        },
      );
      final api = NeteaseApi(
        local: local,
        qqLyrics: _FakeQqLyrics(null),
        amllFetcher: (_) async => '',
      );
      final state = MelodyState(_FakeAudioHandler(), api: api)
        ..current = track
        ..lyricSourceOrder = [LyricSource.netease, LyricSource.amll, LyricSource.qq];
      addTearDown(state.dispose);

      await state.loadLyrics(track);

      expect(state.lyrics, isNotEmpty);
      final lyricLine = state.lyrics.firstWhere((l) => !l.isInterlude);
      expect(lyricLine.translation, '新逐字时间轴翻译');
      expect(lyricLine.words.first.ruby.single.text, 'せかい');
    });
  });

  group('Variable-speed word float curve', () {
    test('short syllables rise and settle quickly while long sustained words glide slowly', () {
      const shortWord = LyricWord(
        'が',
        Duration(milliseconds: 1000),
        Duration(milliseconds: 1160),
      );
      const longWord = LyricWord(
        'Night',
        Duration(milliseconds: 1000),
        Duration(milliseconds: 3400),
      );

      expect(
        lyricWordFloatOffset(const Duration(milliseconds: 999), shortWord),
        0,
      );
      expect(
        lyricWordFloatOffset(
          const Duration(milliseconds: 1000),
          const LyricWord('x', Duration(seconds: 1), Duration(seconds: 1)),
        ),
        0,
      );

      // 80ms after onset: short syllable has nearly reached its apex, while
      // the 2.4s sustained word has barely lifted (< 5% of its travel).
      final shortAt80 = lyricWordFloatOffset(
        const Duration(milliseconds: 1080),
        shortWord,
      ).abs();
      final longAt80 = lyricWordFloatOffset(
        const Duration(milliseconds: 1080),
        longWord,
      ).abs();
      final longPeak = lyricWordFloatOffset(
        const Duration(milliseconds: 2200),
        longWord,
      ).abs();
      expect(shortAt80, inInclusiveRange(1.4, 2.2));
      expect(longAt80, lessThan(0.2));
      expect(longPeak, inInclusiveRange(2.8, 3.3));
      expect(longPeak, greaterThan(shortAt80));

      // Short word returns to baseline cleanly by 400ms after onset, while
      // the long word is still slowly descending at 3200ms (2.2s after onset).
      expect(
        lyricWordFloatOffset(const Duration(milliseconds: 1400), shortWord),
        0,
      );
      final longDescending = lyricWordFloatOffset(
        const Duration(milliseconds: 3200),
        longWord,
      ).abs();
      expect(longDescending, inExclusiveRange(0.15, 2.9));
    });

    test('lyricWordColorProgress eases smoothly with the lift curve and English words sweep per-letter', () {
      const word = LyricWord(
        '世界',
        Duration(milliseconds: 1000),
        Duration(milliseconds: 2000),
      );
      expect(lyricWordColorProgress(const Duration(milliseconds: 999), word), 0.0);
      final early = lyricWordColorProgress(const Duration(milliseconds: 1120), word);
      final midRise = lyricWordColorProgress(const Duration(milliseconds: 1240), word);
      final settled = lyricWordColorProgress(const Duration(milliseconds: 1500), word);
      expect(early, inExclusiveRange(0.0, 0.3));
      expect(midRise, inExclusiveRange(0.35, 0.65));
      expect(settled, 1.0);

      expect(isKaraokeLatinWord('Hello '), isTrue);
      expect(isKaraokeLatinWord("don't"), isTrue);
      expect(isKaraokeLatinWord('A'), isFalse);
      expect(isKaraokeLatinWord('世界'), isFalse);

      const enWord = LyricWord(
        'Hello ',
        Duration(milliseconds: 1000),
        Duration(milliseconds: 1600),
      );
      final firstWin = karaokeLetterWindow(enWord, 0, 5);
      final lastWin = karaokeLetterWindow(enWord, 4, 5);
      expect(firstWin.start, const Duration(milliseconds: 1000));
      expect(lastWin.start, greaterThan(firstWin.start));
      expect(lastWin.end, const Duration(milliseconds: 1600));
    });

    testWidgets('English karaoke word renders smooth per-letter sweep while active and collapses when settled', (
      tester,
    ) async {
      final state = _RubyWidgetState(lyrics: const []);
      final clock = ValueNotifier(const Duration(milliseconds: 1150));
      addTearDown(state.dispose);
      addTearDown(clock.dispose);

      await tester.pumpWidget(
        MelodyScope(
          state: state,
          child: MaterialApp(
            home: Scaffold(
              body: KaraokeWords(
                words: const [
                  LyricWord(
                    'Hello ',
                    Duration(milliseconds: 1000),
                    Duration(milliseconds: 1800),
                  ),
                ],
                positionListenable: clock,
                alignment: WrapAlignment.start,
                accentColor: Colors.red,
                inkColor: Colors.black,
              ),
            ),
          ),
        ),
      );

      // Early in the word: 'H' is ahead of 'o' in color progress, and letters
      // stay on the exact same baseline (no per-letter vertical Transform).
      expect(find.text('H'), findsOneWidget);
      expect(find.text('o'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(Row),
          matching: find.byType(Transform),
        ),
        findsNothing,
      );
      final hColor = tester.widget<Text>(find.text('H')).style!.color!;
      final oColor = tester.widget<Text>(find.text('o')).style!.color!;
      expect(hColor, isNot(equals(oColor)));

      // After the word finishes, it collapses back to a single Text.
      clock.value = const Duration(milliseconds: 1900);
      await tester.pump();
      expect(find.text('Hello '), findsOneWidget);
      expect(tester.widget<Text>(find.text('Hello ')).style!.color, Colors.red);

      await tester.pumpWidget(const SizedBox());
    });
  });

  group('QqMusicLyrics matching & query normalization', () {
    test('cleanSearchQuery removes parenthetical subtitles cleanly', () {
      expect(
        QqMusicLyrics.cleanSearchQuery(
          '世界が終るまでは… (直到世界尽头) (《灌篮高手》片尾曲) WANDS',
        ),
        '世界が終るまでは… WANDS',
      );
    });

    test('pickBestCandidate matches script variants, reordered artists, and rejects live covers', () {
      const target = Track(
        id: '1',
        title: 'Lemon',
        artist: '米津玄师',
        album: 'Lemon',
        coverUrl: '',
        duration: Duration(seconds: 256),
      );
      final candidates = [
        const QqLyricCandidate(
          Track(
            id: 'qq:100',
            title: 'Lemon (Live)',
            artist: '米津玄师',
            album: 'Live',
            coverUrl: '',
            duration: Duration(seconds: 256),
          ),
          100,
        ),
        const QqLyricCandidate(
          Track(
            id: 'qq:200',
            title: 'Lemon',
            artist: '米津玄師',
            album: 'Lemon',
            coverUrl: '',
            duration: Duration(seconds: 255),
          ),
          200,
        ),
      ];
      final picked = QqMusicLyrics.pickBestCandidate(target, candidates);
      expect(picked?.songId, 200);

      const duet = Track(
        id: '2',
        title: 'Duet Song',
        artist: 'Alice / Bob',
        album: '',
        coverUrl: '',
        duration: Duration(seconds: 210),
      );
      final duetPicked = QqMusicLyrics.pickBestCandidate(duet, const [
        QqLyricCandidate(
          Track(
            id: 'qq:300',
            title: 'Duet Song',
            artist: 'Bob / Alice',
            album: '',
            coverUrl: '',
            duration: Duration(seconds: 211),
          ),
          300,
        ),
      ]);
      expect(duetPicked?.songId, 300);
    });
  });
}
