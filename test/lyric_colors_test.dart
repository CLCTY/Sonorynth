import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:sonorynth/lyric_colors.dart';
import 'package:sonorynth/app_state.dart';
import 'package:sonorynth/models.dart';
import 'package:sonorynth/ui.dart';

class _FakePlayer extends Fake implements AudioPlayer {
  Duration currentPosition = const Duration(milliseconds: 1000);
  @override
  Duration get position => currentPosition;
}

class _State extends ChangeNotifier implements MelodyState {
  final _FakePlayer fakePlayer = _FakePlayer();
  @override
  final ValueNotifier<PlaybackTimeline> playbackTimeline = ValueNotifier(
    const PlaybackTimeline(
      position: Duration(seconds: 1),
      duration: Duration(minutes: 3),
    ),
  );
  @override
  Duration get duration => const Duration(minutes: 3);
  @override
  Duration get position => fakePlayer.currentPosition;
  @override
  bool get preparingPlayback => false;
  @override
  AudioPlayer get player => fakePlayer;
  @override
  bool get playing => true;
  @override
  int get lyricDelayMs => 0;
  @override
  int get lyricFrameRate => 30;
  @override
  double get lyricScrollMass => 1.0;
  @override
  double get lyricScrollStiffness => 210.0;
  @override
  double get lyricScrollDamping => 25.0;
  @override
  bool get gradientPlayerBackground => false;
  @override
  bool get singleColorPlayerBackground => false;
  @override
  bool get efficientRendering => true;
  @override
  bool get lyricLazyKaraokeMount => false;
  @override
  bool get loadingLyrics => false;
  @override
  bool get instrumentalLyrics => false;
  @override
  bool get lyricBlur => true;
  @override
  bool get karaokeLyrics => true;
  @override
  LyricHighlightStyle lyricHighlightStyle = LyricHighlightStyle.albumAdaptive;
  @override
  int lyricDockHideDelaySeconds = 5;
  @override
  bool get showTranslation => false;
  @override
  bool get showRuby => true;
  @override
  List<Color> get coverPalette => const [Colors.blue];
  @override
  List<Color> get flowPalette => const [Colors.blue];
  @override
  Track get current => const Track(
    id: 't1',
    title: 'Song',
    artist: 'Artist',
    album: 'Album',
    coverUrl: '',
  );
  @override
  List<LyricLine> lyrics = const [
    LyricLine(
      start: Duration(seconds: 0),
      end: Duration(seconds: 3),
      text: '第一句歌词',
      words: [
        LyricWord('第一句', Duration(seconds: 0), Duration(seconds: 1)),
        LyricWord('歌词', Duration(seconds: 1), Duration(seconds: 3)),
      ],
    ),
    LyricLine(
      start: Duration(seconds: 3),
      end: Duration(seconds: 6),
      text: '第二句待播放歌词',
      words: [
        LyricWord('第二句', Duration(seconds: 3), Duration(seconds: 4)),
        LyricWord('待播放歌词', Duration(seconds: 4), Duration(seconds: 6)),
      ],
    ),
    LyricLine(
      start: Duration(seconds: 6),
      end: Duration(seconds: 9),
      text: '第三句歌词',
    ),
  ];
  @override
  FontWeight get emphasisWeight => FontWeight.w600;
  @override
  FontWeight get normalWeight => FontWeight.w400;
  @override
  AudioQuality get quality => AudioQuality.standard;
  @override
  bool get shuffleEnabled => false;
  @override
  bool get uiElementAnimations => false;
  @override
  PlaybackRepeatMode get repeatMode => PlaybackRepeatMode.all;
  @override
  int cardShape(String id, int fallback) => fallback;
  @override
  bool isLiked(Track track) => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('played and active words retain their role colour', (
    tester,
  ) async {
    final state = _State();
    final clock = ValueNotifier(const Duration(milliseconds: 1500));
    addTearDown(state.dispose);
    addTearDown(clock.dispose);
    await tester.pumpWidget(
      MelodyScope(
        state: state,
        child: MaterialApp(
          home: Scaffold(
            body: KaraokeWords(
              words: const [
                LyricWord('已播', Duration.zero, Duration(seconds: 1)),
                LyricWord('当前', Duration(seconds: 1), Duration(seconds: 2)),
                LyricWord('未播', Duration(seconds: 2), Duration(seconds: 3)),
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
    Color? color(String text) =>
        tester.widget<Text>(find.text(text)).style?.color;
    expect(color('已播'), Colors.red);
    expect(color('当前'), Colors.red);
    expect(color('未播'), isNot(Colors.red));
    clock.value = const Duration(seconds: 4);
    await tester.pump(const Duration(seconds: 1));
    expect(color('未播'), Colors.red);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'glowWhite style highlights played and active words in luminous white',
    (tester) async {
      final state = _State()
        ..lyricHighlightStyle = LyricHighlightStyle.glowWhite;
      final clock = ValueNotifier(const Duration(milliseconds: 1500));
      addTearDown(state.dispose);
      addTearDown(clock.dispose);
      await tester.pumpWidget(
        MelodyScope(
          state: state,
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(
              body: KaraokeWords(
                words: const [
                  LyricWord('已播', Duration.zero, Duration(seconds: 1)),
                  LyricWord('当前', Duration(seconds: 1), Duration(seconds: 2)),
                  LyricWord('未播', Duration(seconds: 2), Duration(seconds: 3)),
                ],
                positionListenable: clock,
                alignment: WrapAlignment.start,
                accentColor: Colors.red,
                inkColor: Colors.grey,
                highlightStyle: LyricHighlightStyle.glowWhite,
              ),
            ),
          ),
        ),
      );
      TextStyle? style(String text) =>
          tester.widget<Text>(find.text(text)).style;
      expect(style('已播')?.color, Colors.white);
      expect(style('当前')?.color, Colors.white);
      expect(style('当前')?.shadows?.isNotEmpty, isTrue);
      expect(style('未播')?.color, isNot(Colors.white));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'LyricsScreen smoothly scales unplayed line when becoming active',
    (tester) async {
      final state = _State();
      addTearDown(state.dispose);
      await tester.pumpWidget(
        MelodyScope(
          state: state,
          child: const MaterialApp(home: LyricsScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      Element line2ScaleElement() {
        final scaleFinder = find.ancestor(
          of: find.text('第二句'),
          matching: find.byType(AnimatedScale),
        );
        return tester.element(scaleFinder.first);
      }

      double line2Scale() {
        final scaleFinder = find.ancestor(
          of: find.text('第二句'),
          matching: find.byType(AnimatedScale),
        );
        final stFinder = find.descendant(
          of: scaleFinder.first,
          matching: find.byType(ScaleTransition),
        );
        final widget = tester.widget<ScaleTransition>(stFinder.first);
        return widget.scale.value;
      }

      // Before line 2 is active
      final initialElement = line2ScaleElement();
      final before = line2Scale();
      expect(before, closeTo(0.84, 0.001));

      // Advance player position to 3100ms (line 2 becomes active)
      state.fakePlayer.currentPosition = const Duration(milliseconds: 3100);
      await tester.pump(
        const Duration(milliseconds: 40),
      ); // ticker fires setState
      final frame0 = line2Scale();
      expect(line2ScaleElement(), same(initialElement));
      expect(frame0, closeTo(0.84, 0.001));

      await tester.pump(const Duration(milliseconds: 16));
      final frame1 = line2Scale();
      expect(frame1, greaterThan(0.84));
      expect(frame1, lessThan(0.92));

      await tester.pump(const Duration(milliseconds: 50));
      final frame66 = line2Scale();
      expect(frame66, greaterThan(frame1));
      expect(frame66, lessThan(1.02));

      await tester.pump(const Duration(milliseconds: 100));
      final frame166 = line2Scale();
      expect(frame166, greaterThan(frame66));
      expect(frame166, lessThan(1.10));

      await tester.pump(const Duration(milliseconds: 350));
      final settled = line2Scale();
      expect(line2ScaleElement(), same(initialElement));
      expect(settled, closeTo(1.10, 0.001));
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'LyricsScreen hides bottom dock after 5s without scrolling and restores on drag',
    (tester) async {
      final state = _State();
      addTearDown(state.dispose);
      await tester.pumpWidget(
        MelodyScope(
          state: state,
          child: const MaterialApp(home: LyricsScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      Offset dockSlideOffset() {
        final dockSlide = find.ancestor(
          of: find.byType(M3EWavyProgressIndicator),
          matching: find.byType(AnimatedSlide),
        );
        return tester.widget<AnimatedSlide>(dockSlide.first).offset;
      }

      expect(dockSlideOffset(), Offset.zero);
      expect(find.byType(BackdropFilter), findsOneWidget);

      // After 5 seconds without user scroll, dock slides out downward
      await tester.pump(const Duration(seconds: 5));
      expect(dockSlideOffset().dy, greaterThan(1.0));
      // BackdropFilter remains mounted during slide-out animation
      expect(find.byType(BackdropFilter), findsOneWidget);

      // Once slide-out completes (+450ms), BackdropFilter unmounts to save GPU
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(BackdropFilter), findsNothing);

      // Dragging the lyrics list immediately restores the dock and its blur
      await tester.drag(find.byType(ListView), const Offset(0, -40));
      await tester.pump();
      expect(dockSlideOffset(), Offset.zero);
      expect(find.byType(BackdropFilter), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'LyricsScreen never hides bottom dock when lyricDockHideDelaySeconds is 0',
    (tester) async {
      final state = _State()..lyricDockHideDelaySeconds = 0;
      addTearDown(state.dispose);
      await tester.pumpWidget(
        MelodyScope(
          state: state,
          child: const MaterialApp(home: LyricsScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      Offset dockSlideOffset() {
        final dockSlide = find.ancestor(
          of: find.byType(M3EWavyProgressIndicator),
          matching: find.byType(AnimatedSlide),
        );
        return tester.widget<AnimatedSlide>(dockSlide.first).offset;
      }

      expect(dockSlideOffset(), Offset.zero);
      expect(find.byType(BackdropFilter), findsOneWidget);

      // Even after 10 seconds without scrolling, dock remains visible
      await tester.pump(const Duration(seconds: 10));
      expect(dockSlideOffset(), Offset.zero);
      expect(find.byType(BackdropFilter), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'overlapping duet and chorus lyrics continue playing across line changes',
    (tester) async {
      final state = _State()
        ..lyrics = const [
          LyricLine(
            start: Duration(seconds: 0),
            end: Duration(seconds: 6),
            text: '主唱第一句',
            agent: 'v1',
            words: [
              LyricWord('主唱', Duration(seconds: 0), Duration(seconds: 2)),
              LyricWord('第一句', Duration(seconds: 2), Duration(seconds: 5)),
            ],
            backgroundText: '合唱尾音',
            backgroundWords: [
              LyricWord('合唱', Duration(seconds: 3), Duration(seconds: 4)),
              LyricWord('尾音', Duration(seconds: 4), Duration(seconds: 6)),
            ],
          ),
          LyricLine(
            start: Duration(seconds: 2),
            end: Duration(seconds: 5),
            text: '对唱切入',
            agent: 'v2',
            alignRight: true,
            words: [
              LyricWord('对唱', Duration(seconds: 2), Duration(seconds: 3)),
              LyricWord('切入', Duration(seconds: 3), Duration(seconds: 5)),
            ],
          ),
        ];
      state.fakePlayer.currentPosition = const Duration(milliseconds: 1500);
      addTearDown(state.dispose);

      await tester.pumpWidget(
        MelodyScope(
          state: state,
          child: const MaterialApp(home: LyricsScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      final role0 = albumLyricRoleColor(state.coverPalette, false, 0);
      final role1 = albumLyricRoleColor(state.coverPalette, false, 1);
      final role2 = albumLyricRoleColor(state.coverPalette, false, 2);

      Color? wordColor(String text) =>
          tester.widget<Text>(find.text(text)).style?.color;

      // At 1.5s, only '主唱' is active; '第一句' and '尾音' are unplayed
      final unplayedLine1 = wordColor('第一句');
      final unplayedBg = wordColor('尾音');
      expect(wordColor('主唱'), role0);
      expect(unplayedLine1, isNot(role0));
      expect(unplayedBg, isNot(role2));

      // At 2.5s, line 2 ('对唱切入') becomes active, while line 1 is still singing '第一句'
      // ('第一句' is 3s long so at +0.5s it is mid-transition toward role0).
      state.fakePlayer.currentPosition = const Duration(milliseconds: 2500);
      await tester.pump(const Duration(milliseconds: 50));
      expect(wordColor('对唱'), role1);
      final midLine1 = wordColor('第一句')!;
      expect(midLine1, isNot(unplayedLine1));
      expect(midLine1.a, greaterThan(unplayedLine1!.a));
      expect(wordColor('尾音'), unplayedBg);

      // At 5.0s, line 1's '第一句' and background vocal '尾音' have both reached full role color
      state.fakePlayer.currentPosition = const Duration(milliseconds: 5000);
      await tester.pump(const Duration(milliseconds: 50));
      expect(wordColor('第一句'), role0);
      expect(wordColor('合唱'), role2);
      expect(wordColor('尾音'), role2);

      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'LyricsScreen keeps unfinished overlapping duet line in viewport before scrolling down',
    (tester) async {
      final state = _State()
        ..lyrics = [
          for (var i = 0; i < 6; i++)
            LyricLine(
              start: Duration(seconds: i),
              end: Duration(seconds: i + 1),
              text: '前序第$i行',
              words: [
                LyricWord(
                  '前序第$i行',
                  Duration(seconds: i),
                  Duration(seconds: i + 1),
                ),
              ],
            ),
          const LyricLine(
            start: Duration(seconds: 6),
            end: Duration(seconds: 12),
            text: '长句主唱对唱行',
            agent: 'v1',
            words: [
              LyricWord('长句主唱', Duration(seconds: 6), Duration(seconds: 9)),
              LyricWord('对唱行', Duration(seconds: 9), Duration(seconds: 12)),
            ],
          ),
          const LyricLine(
            start: Duration(seconds: 7),
            end: Duration(seconds: 13),
            text: '切入副歌对唱行',
            agent: 'v2',
            alignRight: true,
            words: [
              LyricWord('切入副歌', Duration(seconds: 7), Duration(seconds: 10)),
              LyricWord('对唱行', Duration(seconds: 10), Duration(seconds: 13)),
            ],
          ),
          for (var i = 8; i < 18; i++)
            LyricLine(
              start: Duration(seconds: i + 6),
              end: Duration(seconds: i + 7),
              text: '后续第$i行',
            ),
        ];
      state.fakePlayer.currentPosition = const Duration(milliseconds: 6200);
      addTearDown(state.dispose);

      await tester.pumpWidget(
        MelodyScope(
          state: state,
          child: const MaterialApp(home: LyricsScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
      final offsetOnLine6 = scrollable.position.pixels;

      // At 7.5s, line 7 ('切入副歌对唱行') enters, but line 6 ('长句主唱对唱行') is still singing until 12s.
      // Scroll anchor should stay on line 6 so line 6 is not pushed out of the viewport.
      state.fakePlayer.currentPosition = const Duration(milliseconds: 7500);
      await tester.pump(const Duration(milliseconds: 100));
      expect(scrollable.position.pixels, closeTo(offsetOnLine6, 0.5));

      // At 12.2s, line 6 finishes singing while line 7 is still active until 13s;
      // now the viewport advances to anchor on line 7.
      state.fakePlayer.currentPosition = const Duration(milliseconds: 12200);
      await tester.pump(const Duration(milliseconds: 100));
      expect(scrollable.position.pixels, greaterThan(offsetOnLine6 + 20));

      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'landscape PlayerScreen embeds unified Apple Music style LyricsScreen without secondary full-screen entry',
    (tester) async {
      final state = _State();
      addTearDown(state.dispose);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1080, 680);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MelodyScope(
          state: state,
          child: const MaterialApp(home: PlayerScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      // Unified embedded LyricsScreen is directly rendered on the right
      expect(find.byType(LyricsScreen), findsOneWidget);
      expect(
        tester.widget<LyricsScreen>(find.byType(LyricsScreen)).embedded,
        isTrue,
      );
      // KaraokeWords is active in the landscape right pane
      expect(find.byType(KaraokeWords), findsWidgets);
      // Main hero cover is rendered on the left
      expect(find.byType(Cover), findsOneWidget);
      // Material 3 Expressive wavy progress indicator and transport controls are present
      expect(find.byType(M3EWavyProgressIndicator), findsOneWidget);
      expect(find.byIcon(Icons.skip_previous_rounded), findsOneWidget);
      expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
      // No redundant "全屏沉浸歌词" button or "歌词" header in landscape
      expect(find.byIcon(Icons.open_in_full_rounded), findsNothing);
      expect(
        find.text('歌词'),
        findsOneWidget,
      ); // Only the lyric word '歌词' itself

      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'interlude indicator only appears while interlude is active and hides before/after',
    (tester) async {
      final state = _State()
        ..lyrics = const [
          LyricLine(
            start: Duration(seconds: 0),
            end: Duration(seconds: 2),
            text: '第一句歌词',
          ),
          LyricLine(
            start: Duration(seconds: 2),
            end: Duration(seconds: 8),
            text: '',
            isInterlude: true,
          ),
          LyricLine(
            start: Duration(seconds: 8),
            end: Duration(seconds: 11),
            text: '间奏后歌词',
          ),
        ];
      state.fakePlayer.currentPosition = const Duration(milliseconds: 500);
      addTearDown(state.dispose);

      await tester.pumpWidget(
        MelodyScope(
          state: state,
          child: const MaterialApp(home: LyricsScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      // Before interlude starts (at 0.5s), InterludeWait is not mounted
      expect(find.byType(InterludeWait), findsNothing);

      // During interlude (at 4.0s), InterludeWait is mounted and active
      state.fakePlayer.currentPosition = const Duration(milliseconds: 4000);
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(InterludeWait), findsOneWidget);

      // After interlude ends (at 8.5s), InterludeWait disappears again
      state.fakePlayer.currentPosition = const Duration(milliseconds: 8500);
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(InterludeWait), findsNothing);

      await tester.pumpWidget(const SizedBox());
    },
  );
  for (final dark in [false, true]) {
    test('monochrome roles stay neutral and distinct ($dark)', () {
      final roles = List.generate(
        3,
        (i) => albumLyricRoleColor([Colors.grey], dark, i),
      );
      expect(roles.toSet().length, 3);
      for (final color in roles) {
        expect(HSLColor.fromColor(color).saturation, 0);
      }
    });
    test('single hue produces three album-related roles ($dark)', () {
      final roles = List.generate(
        3,
        (i) => albumLyricRoleColor([Colors.red], dark, i),
      );
      expect(roles.toSet().length, 3);
      for (final color in roles) {
        expect(HSLColor.fromColor(color).saturation, greaterThan(.77));
        if (dark) {
          expect(HSLColor.fromColor(color).lightness, lessThan(.68));
        }
      }
    });
  }
}
