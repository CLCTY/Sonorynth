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
  bool get showTranslation => false;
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
