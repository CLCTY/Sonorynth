import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonorynth/app_state.dart';
import 'package:sonorynth/models.dart';
import 'package:sonorynth/ui.dart';

class SpotifyMockState extends ChangeNotifier implements MelodyState {
  @override
  FontWeight get emphasisWeight => FontWeight.w600;
  @override
  bool get floatingNavigationBar => false;
  @override
  AudioQuality quality = AudioQuality.lossless;
  @override
  Set<String> likedTrackIds = {'track-1', 'track-2'};
  @override
  List<Track> recent = [
    const Track(
      id: 'track-1',
      title: '夜曲',
      artist: '周杰伦',
      album: '十一月的萧邦',
      coverUrl: '',
      duration: Duration(minutes: 3, seconds: 45),
    ),
  ];
  @override
  List<Track> queue = [];
  @override
  List<Track> recommendations = [
    const Track(
      id: 'track-2',
      title: '晴天',
      artist: '周杰伦',
      album: '叶惠美',
      coverUrl: '',
      duration: Duration(minutes: 4, seconds: 29),
    ),
  ];
  @override
  List<Track> newReleases = [
    const Track(
      id: 'track-3',
      title: '花海',
      artist: '周杰伦',
      album: '魔杰座',
      coverUrl: '',
      duration: Duration(minutes: 4, seconds: 12),
    ),
  ];
  @override
  List<Track> roamingTracks = [
    const Track(
      id: 'roam-1',
      title: '彩虹',
      artist: '周杰伦',
      album: '我很忙',
      coverUrl: '',
      duration: Duration(minutes: 4, seconds: 23),
    ),
  ];
  @override
  List<Track> cloudHistory = [];
  @override
  Future<List<Track>> fetchRoamingTracks({bool forceRefresh = false}) async {
    return roamingTracks;
  }

  @override
  List<MusicPlaylist> recommendedPlaylists = [
    const MusicPlaylist(
      id: 'rec-1',
      name: '华语经典金曲',
      coverUrl: '',
      tracks: [],
      trackCount: 50,
    ),
  ];
  @override
  List<MusicPlaylist> topLists = [
    const MusicPlaylist(
      id: 'top-1',
      name: '热歌榜',
      coverUrl: '',
      tracks: [],
      trackCount: 100,
    ),
  ];
  @override
  List<MusicPlaylist> playlists = [
    const MusicPlaylist(
      id: 'local-1',
      name: '我的私人歌单',
      coverUrl: '',
      tracks: [],
      trackCount: 12,
    ),
  ];
  @override
  List<MusicPlaylist> cloudPlaylists = [
    const MusicPlaylist(
      id: 'cloud-1',
      name: '云端精选收藏',
      coverUrl: '',
      tracks: [],
      trackCount: 30,
    ),
  ];
  @override
  List<MusicPlaylist> get allPlaylists => [...playlists, ...cloudPlaylists];
  @override
  List<String> hotSearches = ['周杰伦', '林俊杰', '陈奕迅'];
  @override
  List<String> searchHistory = ['七里香', '林俊杰'];
  @override
  String searchKeyword = '';
  @override
  final ValueNotifier<int> tabJumpRequest = ValueNotifier(0);
  @override
  int? requestedTab;
  @override
  List<Track> searchResults = [];
  @override
  bool searching = false;

  @override
  Future<void> search(String keyword) async {
    searchKeyword = keyword.trim();
    if (searchKeyword.isEmpty) {
      searchResults = [];
    } else {
      searchHistory.remove(searchKeyword);
      searchHistory.insert(0, searchKeyword);
      searchResults = [
        Track(
          id: 'sr-1',
          title: '夜曲',
          artist: searchKeyword,
          album: '十一月的萧邦',
          coverUrl: '',
          duration: const Duration(minutes: 3, seconds: 45),
        ),
        Track(
          id: 'sr-2',
          title: '晴天',
          artist: searchKeyword,
          album: '叶惠美',
          coverUrl: '',
          duration: const Duration(minutes: 4, seconds: 29),
        ),
      ];
    }
    notifyListeners();
  }

  @override
  Future<void> jumpToSearch(String artistOrKeyword) async {
    requestedTab = 1;
    tabJumpRequest.value++;
    await search(artistOrKeyword);
  }

  @override
  void removeSearchHistory(String query) {
    searchHistory.remove(query);
    notifyListeners();
  }

  @override
  void clearSearchHistory() {
    searchHistory.clear();
    notifyListeners();
  }

  @override
  bool loggedIn = true;
  @override
  String nickname = '音乐发烧友';
  @override
  String avatarUrl = '';
  @override
  ListeningStats stats = const ListeningStats(totalPlays: 120);
  @override
  bool hasCurrent = true;
  @override
  Track current = const Track(
    id: 'track-1',
    title: '夜曲',
    artist: '周杰伦',
    album: '十一月的萧邦',
    coverUrl: '',
    duration: Duration(minutes: 3, seconds: 45),
  );
  @override
  bool playing = false;
  @override
  Duration position = Duration.zero;
  @override
  Duration duration = const Duration(minutes: 3, seconds: 45);
  @override
  List<Color> coverPalette = const [Color(0xFF1DB954), Color(0xFF121212)];

  @override
  int cardShape(String cardId, int defaultIndex) => defaultIndex;

  @override
  Future<void> playTrack(
    Track track, {
    List<Track>? from,
    Duration startAt = Duration.zero,
  }) async {
    current = track;
    notifyListeners();
  }

  @override
  Future<void> toggleLike(Track track) async {
    if (likedTrackIds.contains(track.id)) {
      likedTrackIds.remove(track.id);
    } else {
      likedTrackIds.add(track.id);
    }
    notifyListeners();
  }

  @override
  Future<List<MusicPlaylist>> fetchCategoryPlaylists(
    String cat, {
    bool forceRefresh = false,
  }) async {
    return [
      MusicPlaylist(
        id: 'cat-$cat',
        name: '$cat 热门精选',
        coverUrl: '',
        tracks: const [],
        trackCount: 25,
      ),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('HomeScreen displays Spotify 6-grid and launches ripple surprise', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = SpotifyMockState();
    await tester.pumpWidget(
      MelodyScope(
        state: state,
        child: const MaterialApp(home: Scaffold(body: HomeScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('我喜欢的音乐'), findsOneWidget);
    expect(find.text('最近播放'), findsOneWidget);
    expect(find.text('我的私人歌单'), findsOneWidget);
    expect(find.text('云端精选收藏'), findsNothing);
    expect(find.text('随心漫游'), findsOneWidget);
    expect(find.text('为你推荐歌单'), findsOneWidget);
    expect(find.text('官方榜单'), findsNothing);

    // Tap 随心漫游
    await tester.tap(find.text('随心漫游').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('随心漫游'), findsWidgets);
    expect(find.text('播放这首'), findsOneWidget);

    // Verify unheard track '彩虹' (from roamingTracks) is prioritized over heard '夜曲'
    expect(find.text('彩虹'), findsWidgets);

    // Skip to next candidate
    await tester.tap(find.byTooltip('换一首'));
    await tester.pump(const Duration(milliseconds: 500));

    // Play
    await tester.tap(find.text('播放这首'));
    await tester.pumpAndSettle();
  });

  testWidgets('ExploreScreen renders Spotify genre cards and categories', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = SpotifyMockState();
    await tester.pumpWidget(
      MelodyScope(
        state: state,
        child: const MaterialApp(home: Scaffold(body: ExploreScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('浏览分类'), findsOneWidget);
    expect(find.text('官方巅峰榜'), findsOneWidget);
    expect(find.text('新声风向标 · 新歌速递'), findsOneWidget);
    expect(find.text('甄选歌单'), findsNothing);
    expect(find.text('华语流行'), findsOneWidget);
    expect(find.text('摇滚力量'), findsOneWidget);
    expect(find.text('慢调民谣'), findsOneWidget);

    // Tap genre card navigates to CategoryPlaylistsScreen
    await tester.tap(find.text('华语流行'));
    await tester.pumpAndSettle();

    expect(find.text('华语流行'), findsOneWidget);
    expect(find.text('华语 热门精选'), findsOneWidget);
  });

  testWidgets('LibraryScreen supports filter chips and grid/list view toggle', (
    tester,
  ) async {
    final state = SpotifyMockState();
    await tester.pumpWidget(
      MelodyScope(
        state: state,
        child: const MaterialApp(home: Scaffold(body: LibraryScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('我喜欢的音乐'), findsOneWidget);
    expect(find.textContaining('最近播放'), findsOneWidget);
    expect(find.textContaining('全部 (2)'), findsOneWidget);
    expect(find.textContaining('自建与本地 (1)'), findsOneWidget);
    expect(find.textContaining('云端收藏 (1)'), findsOneWidget);

    // Toggle filter to 自建与本地
    await tester.tap(find.textContaining('自建与本地'));
    await tester.pumpAndSettle();
    expect(find.text('我的私人歌单'), findsOneWidget);
    expect(find.text('云端精选收藏'), findsNothing);

    // Toggle filter to 云端收藏
    await tester.tap(find.textContaining('云端收藏'));
    await tester.pumpAndSettle();
    expect(find.text('云端精选收藏'), findsOneWidget);
    expect(find.text('我的私人歌单'), findsNothing);

    // Toggle view mode between grid and list
    final toggleButton = find.byTooltip('切换为列表');
    expect(toggleButton, findsOneWidget);
    await tester.tap(toggleButton);
    await tester.pumpAndSettle();

    expect(find.byTooltip('切换为网格'), findsOneWidget);
  });

  testWidgets(
    'ExploreScreen shows suggestions popover on search bar tap and renders top hit card',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final state = SpotifyMockState()..hasCurrent = false;
      await tester.pumpWidget(
        MelodyScope(
          state: state,
          child: const MaterialApp(home: Scaffold(body: ExploreScreen())),
        ),
      );
      await tester.pumpAndSettle();

      // Initially clean: suggestions are hidden until search box is tapped
      expect(find.text('最近搜索'), findsNothing);
      expect(find.text('大家都在搜'), findsNothing);
      expect(find.text('浏览分类'), findsOneWidget);

      // Tap search bar to pop up suggestions
      await tester.tap(find.byType(SearchBar));
      await tester.pumpAndSettle();

      expect(find.text('最近搜索'), findsOneWidget);
      expect(find.text('大家都在搜'), findsOneWidget);
      expect(find.text('七里香'), findsOneWidget);

      // Tap hot search item '周杰伦'
      await tester.tap(find.text('周杰伦').first);
      await tester.pumpAndSettle();

      expect(state.searchKeyword, '周杰伦');
      expect(find.text('最佳匹配 · 歌手热曲'), findsOneWidget);
      expect(find.text('播放歌手热曲'), findsOneWidget);
      expect(find.textContaining('歌手匹配 (2)'), findsOneWidget);
    },
  );

  testWidgets(
    'Landscape viewport switches AppShell to NavigationRail and splits 随心漫游',
    (tester) async {
      tester.view.physicalSize = const Size(800, 390);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final state = SpotifyMockState()..hasCurrent = false;
      await tester.pumpWidget(
        MelodyScope(
          state: state,
          child: const MaterialApp(home: AppShell()),
        ),
      );
      await tester.pumpAndSettle();

      // Landscape uses NavigationRail on the left
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);

      // Open 随心漫游 in landscape and verify split layout renders without overflow
      await tester.tap(find.text('随心漫游').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('播放这首'), findsOneWidget);
      expect(find.text('彩虹'), findsWidgets);
    },
  );
}
