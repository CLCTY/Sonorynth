import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'app_state.dart';
import 'artwork_image.dart';
import 'lyrics_parser.dart';
import 'm3e_beat_stage.dart';
import 'models.dart';
import 'lyric_colors.dart';
import 'ui_motion.dart';

// Keep album hue in the glyphs while reserving luminance for readability.
Color _albumLyricInk(List<Color> palette, bool dark) {
  final source = palette.isEmpty
      ? HSLColor.fromColor(Colors.grey)
      : palette
            .map(HSLColor.fromColor)
            .reduce((a, b) => a.saturation >= b.saturation ? a : b);
  return source
      .withSaturation(
        source.saturation <= .02
            ? 0
            : (source.saturation * .85).clamp(.24, .72),
      )
      .withLightness(dark ? .95 : .12)
      .toColor();
}

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

const double _dockHeight = 72;
const double _dockBottomGap = 12;
const double _dockPlayerGap = 8;

class _AppShellState extends State<AppShell> {
  late final PageController controller;
  int selectedPage = 0;
  int? targetPage;
  MelodyState? _boundState;

  @override
  void initState() {
    super.initState();
    controller = PageController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = MelodyScope.read(context);
    if (_boundState != state) {
      _boundState?.tabJumpRequest.removeListener(_onTabJumpRequested);
      _boundState = state;
      _boundState!.tabJumpRequest.addListener(_onTabJumpRequested);
    }
  }

  void _onTabJumpRequested() {
    final target = _boundState?.requestedTab;
    if (target != null && mounted) {
      _boundState?.requestedTab = null;
      selectPage(target);
    }
  }

  @override
  void dispose() {
    _boundState?.tabJumpRequest.removeListener(_onTabJumpRequested);
    controller.dispose();
    super.dispose();
  }

  void selectPage(int index) {
    if (index == selectedPage) return;
    targetPage = index;
    setState(() => selectedPage = index);
    if (MediaQuery.disableAnimationsOf(context) ||
        !MelodyScope.read(context).uiElementAnimations) {
      controller.jumpToPage(index);
    } else {
      controller.animateToPage(
        index,
        duration: Duration(
          milliseconds: (index - (controller.page ?? index)).abs() > 1
              ? 340
              : 260,
        ),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void pageChanged(int index) {
    if (targetPage != null) {
      if (index == targetPage) targetPage = null;
      return;
    }
    if (index != selectedPage) setState(() => selectedPage = index);
  }

  @override
  Widget build(BuildContext context) {
    final state = MelodyScope.of(context);
    const pages = [HomeScreen(), ExploreScreen(), LibraryScreen()];
    final systemBottom = MediaQuery.paddingOf(context).bottom;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide =
            constraints.maxWidth >= 840 ||
            (constraints.maxWidth >= 600 &&
                constraints.maxWidth > constraints.maxHeight * 1.15);
        final content = SafeArea(
          bottom: false,
          child: Stack(
            children: [
              Positioned.fill(
                // The solid mini player floats over the full scroll viewport.
                // Scroll content supplies trailing space, not an opaque strip.
                bottom: 0,
                child: NotificationListener<ScrollEndNotification>(
                  onNotification: (event) {
                    if (event.depth == 0 && controller.hasClients) {
                      final settled = controller.page!.round();
                      targetPage = null;
                      if (selectedPage != settled) {
                        setState(() => selectedPage = settled);
                      }
                    }
                    return false;
                  },
                  child: PageView(
                    controller: controller,
                    onPageChanged: pageChanged,
                    physics: const BouncingScrollPhysics(),
                    children: [
                      for (var index = 0; index < pages.length; index++)
                        TickerMode(
                          enabled: selectedPage == index,
                          // Do not cache an entire tab as a GPU texture. Rapid
                          // tab changes can retain multiple full-screen layers
                          // on some Android Vulkan drivers.
                          // PageView already supplies the page transition.
                          // Keep card entrances without fading the whole page.
                          child: pages[index],
                        ),
                    ],
                  ),
                ),
              ),
              if (state.hasCurrent && (wide || !state.floatingNavigationBar))
                Positioned(
                  left: wide ? 12 : 0,
                  right: wide ? 12 : 0,
                  bottom: wide
                      ? 16 + systemBottom
                      : !state.floatingNavigationBar
                      ? 10
                      : systemBottom +
                            _dockBottomGap +
                            _dockHeight +
                            _dockPlayerGap,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: wide ? 720 : double.infinity,
                      ),
                      child: RepaintBoundary(
                        child: MiniPlayerHero(state: state),
                      ),
                    ),
                  ),
                ),
              if (!wide && state.floatingNavigationBar)
                Positioned(
                  left: 24,
                  right: 24,
                  bottom: systemBottom + 12,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 400),
                      child: RepaintBoundary(
                        child: _DockConcept(
                          state: state,
                          selectedIndex: selectedPage,
                          onDestinationSelected: selectPage,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
        if (wide) {
          return Scaffold(
            body: Row(
              children: [
                SafeArea(
                  right: false,
                  child: _GlassSurface(
                    enabled: false,
                    borderRadius: BorderRadius.zero,
                    child: NavigationRail(
                      selectedIndex: selectedPage,
                      onDestinationSelected: selectPage,
                      labelType: NavigationRailLabelType.all,
                      groupAlignment: -.55,
                      destinations: const [
                        NavigationRailDestination(
                          icon: Icon(Icons.home_outlined),
                          selectedIcon: Icon(Icons.home_rounded),
                          label: Text('首页'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.explore_outlined),
                          selectedIcon: Icon(Icons.explore_rounded),
                          label: Text('探索'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.person_outline_rounded),
                          selectedIcon: Icon(Icons.person_rounded),
                          label: Text('我的'),
                        ),
                      ],
                    ),
                  ),
                ),
                const VerticalDivider(width: 1),
                Expanded(child: content),
              ],
            ),
          );
        }
        return Scaffold(
          body: content,
          bottomNavigationBar: state.floatingNavigationBar
              ? null
              : NavigationBar(
                  selectedIndex: selectedPage,
                  onDestinationSelected: selectPage,
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.home_outlined),
                      selectedIcon: Icon(Icons.home_rounded),
                      label: '首页',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.explore_outlined),
                      selectedIcon: Icon(Icons.explore_rounded),
                      label: '探索',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.person_outline_rounded),
                      selectedIcon: Icon(Icons.person_rounded),
                      label: '我的',
                    ),
                  ],
                ),
        );
      },
    );
  }
}

class _DockConcept extends StatelessWidget {
  const _DockConcept({
    required this.state,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });
  final MelodyState state;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (state.hasCurrent) ...[
        FloatingMiniPlayer(state: state),
        const SizedBox(height: _dockPlayerGap),
      ],
      _FloatingNavigationDock(
        selectedIndex: selectedIndex,
        onDestinationSelected: onDestinationSelected,
      ),
    ],
  );
}

class _PlayerElementHero extends StatelessWidget {
  const _PlayerElementHero({
    required this.tag,
    required this.child,
    this.shape,
    this.swapIdentity,
  });
  final String tag;
  final Widget child;
  final ShapeBorder? shape;
  final Object? swapIdentity;

  @override
  Widget build(BuildContext context) {
    if (!MelodyScope.of(context).uiElementAnimations) return child;
    final scheme = Theme.of(context).colorScheme;
    final button = child is ExpressiveIconButton
        ? child as ExpressiveIconButton
        : null;
    final text = child is Text ? child as Text : null;
    return Hero(
      tag: tag,
      transitionOnUserGestures: true,
      createRectTween: (begin, end) =>
          (tag == 'now-title' || tag == 'now-artist') &&
              begin != null &&
              end != null
          ? _PlayerLabelRectTween(begin: begin, end: end)
          : RectTween(begin: begin, end: end),
      flightShuttleBuilder: (context, animation, direction, from, to) {
        final start = (from.widget as Hero).child as _PlayerElementData;
        final end = (to.widget as Hero).child as _PlayerElementData;
        final coverOutline = tag == 'now-cover'
            ? _PlayerCoverOutlineTween(
                start.shape!,
                end.shape!,
                (from.findRenderObject()! as RenderBox).size,
                (to.findRenderObject()! as RenderBox).size,
              )
            : null;
        final cover = tag == 'now-cover'
            ? FittedBox(
                fit: BoxFit.fill,
                child: Cover(
                  track: (end.child as Cover).track,
                  size: 500,
                  radius: 0,
                ),
              )
            : null;
        return AnimatedBuilder(
          key: ValueKey('player-flight-$tag'),
          animation: animation,
          child: cover,
          builder: (context, cover) {
            final t = direction == HeroFlightDirection.push
                ? animation.value
                : 1 - animation.value;
            if (tag == 'now-play') {
              final border =
                  ShapeBorder.lerp(start.shape, end.shape, t)!
                      as RoundedRectangleBorder;
              return DecoratedBox(
                decoration: BoxDecoration(
                  color: Color.lerp(start.fill, end.fill, t),
                  borderRadius: border.borderRadius,
                ),
                child: Center(
                  child: Icon(
                    end.icon,
                    color: Color.lerp(start.ink, end.ink, t),
                    size:
                        start.iconSize! + (end.iconSize! - start.iconSize!) * t,
                  ),
                ),
              );
            }
            if (tag == 'now-cover') {
              return ClipPath(
                clipper: _PlayerCoverClipper(coverOutline!, t),
                child: cover,
              );
            }
            final label = end.child as Text;
            return Material(
              type: MaterialType.transparency,
              child: Text(
                label.data!,
                style: TextStyle.lerp(start.textStyle, end.textStyle, t),
                maxLines: label.maxLines,
                overflow: TextOverflow.ellipsis,
              ),
            );
          },
        );
      },
      child: _PlayerElementData(
        shape: button == null
            ? shape
            : RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(
                  button.size * (button.selected ? .3 : .5),
                ),
              ),
        textStyle: text == null
            ? null
            : DefaultTextStyle.of(context).style.merge(text.style),
        fill:
            button?.backgroundColor ??
            (button?.tonal == true
                ? scheme.secondaryContainer
                : scheme.primary),
        ink:
            button?.foregroundColor ??
            (button?.tonal == true
                ? scheme.onSecondaryContainer
                : scheme.onPrimary),
        icon: button?.icon is Icon ? (button!.icon as Icon).icon : null,
        iconSize: button?.iconSize,
        swapIdentity: swapIdentity,
        child: child,
      ),
    );
  }
}

class _PlayerCoverOutlineTween {
  _PlayerCoverOutlineTween(this.begin, this.end, Size beginSize, Size endSize)
    : beginPoints = _outline(begin, beginSize),
      endPoints = _outline(end, endSize);

  final ShapeBorder begin;
  final ShapeBorder end;
  final List<Offset> beginPoints;
  final List<Offset> endPoints;

  static final Map<(ShapeBorder, int, int), List<Offset>> _outlineCache = {};

  static List<Offset> _outline(ShapeBorder shape, Size size) {
    final key = (shape, (size.width * 10).round(), (size.height * 10).round());
    final cached = _outlineCache[key];
    if (cached != null) return cached;
    final path = shape.getOuterPath(Offset.zero & size);
    final center = size.center(Offset.zero);
    final diagonal = math.sqrt(
      size.width * size.width + size.height * size.height,
    );
    final points = List<Offset>.generate(128, (index) {
      final angle = -math.pi / 2 + index * 2 * math.pi / 128;
      final direction = Offset(math.cos(angle), math.sin(angle));
      double low = 0;
      double high = diagonal;
      for (var sample = 0; sample < 14; sample++) {
        final distance = (low + high) / 2;
        if (path.contains(center + direction * distance)) {
          low = distance;
        } else {
          high = distance;
        }
      }
      final point = center + direction * low;
      return Offset(point.dx / size.width, point.dy / size.height);
    }, growable: false);
    if (_outlineCache.length >= 24) {
      _outlineCache.remove(_outlineCache.keys.first);
    }
    return _outlineCache[key] = points;
  }
}

class _PlayerCoverClipper extends CustomClipper<Path> {
  const _PlayerCoverClipper(this.outline, this.progress);
  final _PlayerCoverOutlineTween outline;
  final double progress;

  @override
  Path getClip(Size size) {
    if (progress <= 0) return outline.begin.getOuterPath(Offset.zero & size);
    if (progress >= 1) return outline.end.getOuterPath(Offset.zero & size);
    final path = Path();
    for (var i = 0; i < outline.beginPoints.length; i++) {
      final point = Offset.lerp(
        outline.beginPoints[i],
        outline.endPoints[i],
        progress,
      )!;
      if (i == 0) {
        path.moveTo(point.dx * size.width, point.dy * size.height);
      } else {
        path.lineTo(point.dx * size.width, point.dy * size.height);
      }
    }
    return path..close();
  }

  @override
  bool shouldReclip(_PlayerCoverClipper oldClipper) =>
      oldClipper.outline != outline || oldClipper.progress != progress;
}

// Route the labels below the growing cover instead of cutting through it.
// One control point gives opening and closing the same geometric path.
class _PlayerLabelRectTween extends RectTween {
  _PlayerLabelRectTween({required Rect begin, required Rect end})
    : super(begin: begin, end: end);

  @override
  Rect lerp(double t) {
    final bounds = super.lerp(t)!;
    final mini = begin!.height <= end!.height ? begin! : end!;
    final control = mini.topLeft + const Offset(96, 64);
    final position = Offset.lerp(
      Offset.lerp(begin!.topLeft, control, t),
      Offset.lerp(control, end!.topLeft, t),
      t,
    )!;
    return position & bounds.size;
  }
}

class _PlayerElementData extends StatelessWidget {
  const _PlayerElementData({
    required this.child,
    this.shape,
    this.textStyle,
    this.fill,
    this.ink,
    this.icon,
    this.iconSize,
    this.swapIdentity,
  });
  final Widget child;
  final ShapeBorder? shape;
  final TextStyle? textStyle;
  final Color? fill;
  final Color? ink;
  final IconData? icon;
  final double? iconSize;
  final Object? swapIdentity;

  @override
  Widget build(BuildContext context) {
    Widget content = swapIdentity == null
        ? child
        : MotionSwap(identity: swapIdentity!, child: child);
    if (shape != null && child is! ExpressiveIconButton) {
      content = ClipPath(
        clipper: ShapeBorderClipper(shape: shape!),
        // Match the flight's image and placeholder scale at the handoff.
        child: FittedBox(fit: BoxFit.fill, child: content),
      );
    }
    return content;
  }
}

class FloatingMiniPlayer extends StatelessWidget {
  const FloatingMiniPlayer({super.key, required this.state});
  final MelodyState state;

  void _open(BuildContext context) {
    final box = context.findRenderObject() as RenderBox;
    final origin = box.localToGlobal(Offset.zero);
    Navigator.push(
      context,
      _NowPlayingDrawerRoute(
        sourceRect: origin & box.size,
        sourceRadius: 20,
        floatingSource: true,
        interactiveOpening: false,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(20);
    final gradient = _miniGradient(state, scheme);
    final fg = _miniForeground(gradient);
    return Material(
      color: gradient.last,
      elevation: 2,
      shadowColor: scheme.shadow.withValues(alpha: .12),
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: Builder(
        builder: (surfaceContext) => GestureDetector(
          onVerticalDragEnd: (details) {
            if ((details.primaryVelocity ?? 0) < -150) {
              _open(surfaceContext);
            }
          },
          child: InkWell(
            onTap: () => _open(surfaceContext),
            child: SizedBox(
              height: 66,
              child: Stack(
                children: [
                  Positioned.fill(child: _MiniGradientFill(colors: gradient)),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 0, 6, 3),
                    child: Row(
                      children: [
                        Expanded(
                          child: _MiniSwipeSkip(
                            onSkip: state.skip,
                            child: Row(
                              children: [
                                _PlayerElementHero(
                                  tag: 'now-cover',
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  swapIdentity: state.current.id,
                                  child: Cover(
                                    track: state.current,
                                    size: 42,
                                    radius: 0,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      _PlayerElementHero(
                                        tag: 'now-title',
                                        swapIdentity: state.current.id,
                                        child: Text(
                                          state.current.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleSmall
                                              ?.copyWith(color: fg),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      _PlayerElementHero(
                                        tag: 'now-artist',
                                        swapIdentity: state.current.id,
                                        child: Text(
                                          state.current.artist,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall
                                              ?.copyWith(
                                                color: fg.withValues(
                                                  alpha: .74,
                                                ),
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        _PlayerElementHero(
                          tag: 'now-play',
                          child: ExpressiveIconButton(
                            size: 44,
                            tonal: true,
                            backgroundColor: fg.withValues(alpha: .16),
                            foregroundColor: fg,
                            selected: state.playing,
                            tooltip: state.playing ? '暂停' : '播放',
                            onPressed: state.togglePlay,
                            icon: Icon(
                              state.playing
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                            ),
                          ),
                        ),
                        _QueueButton(color: fg),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 14,
                    right: 14,
                    bottom: 0,
                    child: _PlaybackTimelineBuilder(
                      state: state,
                      builder: (context, timeline) => ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          minHeight: 2,
                          value: timeline.duration.inMilliseconds == 0
                              ? 0
                              : (timeline.position.inMilliseconds /
                                        timeline.duration.inMilliseconds)
                                    .clamp(0, 1),
                          color: fg.withValues(alpha: .8),
                          backgroundColor: fg.withValues(alpha: .2),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FloatingNavigationDock extends StatelessWidget {
  const _FloatingNavigationDock({
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(32);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: scheme.shadow.withValues(
              alpha: scheme.brightness == Brightness.dark ? .24 : .12,
            ),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Material(
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .5)),
        ),
        clipBehavior: Clip.antiAlias,
        child: MediaQuery.removePadding(
          context: context,
          removeBottom: true,
          child: SizedBox(
            height: _dockHeight,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: 1 / 3,
                          heightFactor: 1,
                          child: AnimatedSlide(
                            offset: Offset(selectedIndex.toDouble(), 0),
                            duration: motionDuration(context, 320),
                            curve: Curves.easeOutCubic,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3,
                              ),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: scheme.secondaryContainer,
                                  borderRadius: BorderRadius.circular(26),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (final (index, label, icon, selectedIcon) in const [
                        (0, '首页', Icons.home_outlined, Icons.home_rounded),
                        (
                          1,
                          '探索',
                          Icons.explore_outlined,
                          Icons.explore_rounded,
                        ),
                        (
                          2,
                          '我的',
                          Icons.person_outline_rounded,
                          Icons.person_rounded,
                        ),
                      ])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: Semantics(
                              selected: selectedIndex == index,
                              button: true,
                              child: MotionPress(
                                child: AnimatedContainer(
                                  duration:
                                      MediaQuery.disableAnimationsOf(context)
                                      ? Duration.zero
                                      : const Duration(milliseconds: 250),
                                  curve: Curves.easeOutCubic,
                                  decoration: BoxDecoration(
                                    color: Colors.transparent,
                                    borderRadius: BorderRadius.circular(26),
                                  ),
                                  child: Material(
                                    type: MaterialType.transparency,
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(26),
                                      onTap: () => onDestinationSelected(index),
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          MotionSwap(
                                            identity: selectedIndex == index,
                                            child: Icon(
                                              selectedIndex == index
                                                  ? selectedIcon
                                                  : icon,
                                              color: selectedIndex == index
                                                  ? scheme.onSecondaryContainer
                                                  : scheme.onSurfaceVariant,
                                              size: 24,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            label,
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelMedium
                                                ?.copyWith(
                                                  color: selectedIndex == index
                                                      ? scheme
                                                            .onSecondaryContainer
                                                      : scheme.onSurfaceVariant,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassSurface extends StatelessWidget {
  const _GlassSurface({
    required this.enabled,
    required this.borderRadius,
    required this.child,
    this.surfaceAlpha = .58,
    this.blurSigma = 16,
  });

  final bool enabled;
  final BorderRadius borderRadius;
  final Widget child;
  final double surfaceAlpha;
  final double blurSigma;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return ClipRRect(
      borderRadius: borderRadius,
      child: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(
                  sigmaX: blurSigma,
                  sigmaY: blurSigma,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
          RepaintBoundary(child: child),
        ],
      ),
    );
  }
}

/// 顶底边缘渐变遮罩。
class _EdgeScrim extends StatelessWidget {
  const _EdgeScrim({required this.fromTop, required this.tint});

  final bool fromTop;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: fromTop ? Alignment.topCenter : Alignment.bottomCenter,
            end: fromTop ? Alignment.bottomCenter : Alignment.topCenter,
            colors: [
              tint,
              tint.withValues(alpha: tint.a * .45),
              tint.withValues(alpha: 0),
            ],
            stops: const [0, .48, 1],
          ),
        ),
      ),
    );
  }
}

/// 歌词行弹簧位移与视口边缘渐隐绘制。
class _LyricSpringAndBlurBox extends SingleChildRenderObjectWidget {
  const _LyricSpringAndBlurBox({
    required this.springOffset,
    this.scrollListenable,
    this.edgeBlurEnabled = false,
    this.topClearStart = 0,
    this.topFadeSpan = 1,
    this.bottomClearEnd = double.infinity,
    this.bottomFadeSpan = 1,
    required super.child,
  });

  final ValueListenable<double> springOffset;
  final Listenable? scrollListenable;
  final bool edgeBlurEnabled;
  final double topClearStart;
  final double topFadeSpan;
  final double bottomClearEnd;
  final double bottomFadeSpan;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLyricSpringAndBlur(
        springOffset: springOffset,
        scrollListenable: scrollListenable,
        edgeBlurEnabled: edgeBlurEnabled,
        topClearStart: topClearStart,
        topFadeSpan: topFadeSpan,
        bottomClearEnd: bottomClearEnd,
        bottomFadeSpan: bottomFadeSpan,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderLyricSpringAndBlur renderObject,
  ) {
    renderObject
      ..springOffset = springOffset
      ..scrollListenable = scrollListenable
      ..edgeBlurEnabled = edgeBlurEnabled
      ..topClearStart = topClearStart
      ..topFadeSpan = topFadeSpan
      ..bottomClearEnd = bottomClearEnd
      ..bottomFadeSpan = bottomFadeSpan;
  }
}

class _RenderLyricSpringAndBlur extends RenderProxyBox {
  _RenderLyricSpringAndBlur({
    required ValueListenable<double> springOffset,
    required Listenable? scrollListenable,
    required bool edgeBlurEnabled,
    required double topClearStart,
    required double topFadeSpan,
    required double bottomClearEnd,
    required double bottomFadeSpan,
  }) : _springOffset = springOffset,
       _scrollListenable = scrollListenable,
       _edgeBlurEnabled = edgeBlurEnabled,
       _topClearStart = topClearStart,
       _topFadeSpan = topFadeSpan,
       _bottomClearEnd = bottomClearEnd,
       _bottomFadeSpan = bottomFadeSpan;

  ValueListenable<double> _springOffset;
  set springOffset(ValueListenable<double> value) {
    if (_springOffset == value) return;
    if (attached) _springOffset.removeListener(_onMotionTick);
    _springOffset = value;
    if (attached) _springOffset.addListener(_onMotionTick);
    markNeedsPaint();
  }

  Listenable? _scrollListenable;
  set scrollListenable(Listenable? value) {
    if (_scrollListenable == value) return;
    if (attached) _scrollListenable?.removeListener(_onMotionTick);
    _scrollListenable = value;
    if (attached) _scrollListenable?.addListener(_onMotionTick);
    markNeedsPaint();
  }

  bool _edgeBlurEnabled;
  set edgeBlurEnabled(bool value) {
    if (_edgeBlurEnabled == value) return;
    _edgeBlurEnabled = value;
    markNeedsPaint();
  }

  double _topClearStart;
  set topClearStart(double value) {
    if (_topClearStart == value) return;
    _topClearStart = value;
    markNeedsPaint();
  }

  double _topFadeSpan;
  set topFadeSpan(double value) {
    if (_topFadeSpan == value) return;
    _topFadeSpan = value;
    markNeedsPaint();
  }

  double _bottomClearEnd;
  set bottomClearEnd(double value) {
    if (_bottomClearEnd == value) return;
    _bottomClearEnd = value;
    markNeedsPaint();
  }

  double _bottomFadeSpan;
  set bottomFadeSpan(double value) {
    if (_bottomFadeSpan == value) return;
    _bottomFadeSpan = value;
    markNeedsPaint();
  }

  final LayerHandle<OpacityLayer> _opacityLayer = LayerHandle<OpacityLayer>();
  final LayerHandle<ImageFilterLayer> _filterLayer =
      LayerHandle<ImageFilterLayer>();

  void _onMotionTick() => markNeedsPaint();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _springOffset.addListener(_onMotionTick);
    _scrollListenable?.addListener(_onMotionTick);
  }

  @override
  void detach() {
    _springOffset.removeListener(_onMotionTick);
    _scrollListenable?.removeListener(_onMotionTick);
    _opacityLayer.layer = null;
    _filterLayer.layer = null;
    super.detach();
  }

  @override
  void dispose() {
    _opacityLayer.layer = null;
    _filterLayer.layer = null;
    super.dispose();
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    final dy = _springOffset.value;
    if (dy != 0) transform.translateByDouble(0.0, dy, 0.0, 1.0);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    final dy = _springOffset.value;
    final shifted = dy == 0 ? offset : offset + Offset(0, dy);
    final globalTop = localToGlobal(Offset.zero).dy + dy;
    final centerY = globalTop + size.height * .5;
    double t = 0;
    if (centerY < _topClearStart) {
      t = ((_topClearStart - centerY) / _topFadeSpan).clamp(0.0, 1.0);
    } else if (centerY > _bottomClearEnd) {
      t = ((centerY - _bottomClearEnd) / _bottomFadeSpan).clamp(0.0, 1.0);
    }
    if (t <= 0.01) {
      _opacityLayer.layer = null;
      _filterLayer.layer = null;
      context.paintChild(child, shifted);
      return;
    }
    if (t >= 0.98) {
      _opacityLayer.layer = null;
      _filterLayer.layer = null;
      return;
    }
    final smooth = t * t * (3 - 2 * t);
    final alpha = ((1.0 - smooth * .96) * 255).round().clamp(0, 255);
    if (alpha <= 4) {
      _opacityLayer.layer = null;
      _filterLayer.layer = null;
      return;
    }
    final sigma = _edgeBlurEnabled
        ? ((smooth * 6.5) * 2).roundToDouble() / 2
        : 0.0;
    _opacityLayer.layer = context.pushOpacity(shifted, alpha, (
      context,
      offset,
    ) {
      if (sigma >= 0.25) {
        final filter = ui.ImageFilter.blur(
          sigmaX: sigma,
          sigmaY: sigma,
          tileMode: TileMode.decal,
        );
        final layer = _filterLayer.layer;
        if (layer == null) {
          _filterLayer.layer = ImageFilterLayer(imageFilter: filter);
        } else {
          layer.imageFilter = filter;
        }
        context.pushLayer(
          _filterLayer.layer!,
          (context, offset) => context.paintChild(child, offset),
          offset,
        );
      } else {
        _filterLayer.layer = null;
        context.paintChild(child, offset);
      }
    }, oldLayer: _opacityLayer.layer);
  }
}

double _shellBottomClearance(BuildContext context, MelodyState state) {
  final systemBottom = MediaQuery.paddingOf(context).bottom;
  final size = MediaQuery.sizeOf(context);
  final wide =
      size.width >= 840 ||
      (size.width >= 600 && size.width > size.height * 1.15);
  if (wide) {
    return state.hasCurrent ? 112 + systemBottom : 28 + systemBottom;
  }
  if (!state.floatingNavigationBar) return state.hasCurrent ? 106 : 16;
  final dockClearance = systemBottom + _dockBottomGap + _dockHeight;
  return dockClearance + (state.hasCurrent ? _dockPlayerGap + 96 : 16);
}

class PageTitle extends StatelessWidget {
  const PageTitle(
    this.title, {
    super.key,
    this.subtitle,
    this.actions = const [],
  });
  final String title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 18, 12, 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.displaySmall?.copyWith(
                  fontSize: 34,
                  height: 1.1,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.4,
                ),
              ),
            ],
          ),
        ),
        ...actions,
      ],
    ),
  );
}

void _playAll(MelodyState state, List<Track> tracks, {bool shuffle = false}) {
  if (tracks.isEmpty) return;
  final list = List<Track>.of(tracks);
  if (shuffle) list.shuffle();
  state.playTrack(list.first, from: list);
}

void _openLiked(BuildContext context, MelodyState state) {
  if (state.cloudPlaylists.isNotEmpty) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PlaylistScreen(playlist: state.cloudPlaylists.first),
      ),
    );
  } else {
    _openTrackCollection(
      context,
      title: '喜欢的歌曲',
      tracks: _knownLikedTracks(state),
      emptyMessage: '暂时没有可显示的喜欢歌曲',
    );
  }
}

class _HomeHeroStage extends StatelessWidget {
  const _HomeHeroStage({
    required this.leadTrack,
    required this.state,
    required this.playlist,
    this.isFreshDiscovery = false,
  });

  final Track leadTrack;
  final MelodyState state;
  final List<Track> playlist;
  final bool isFreshDiscovery;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tagLabel = isFreshDiscovery
        ? '今日推荐'
        : (state.recent.isNotEmpty ? '继续收听' : '今日焦点');
    final playList = playlist.isNotEmpty ? playlist : [leadTrack];
    final tint = Color(leadTrack.seedColor);

    return MotionEntrance(
      order: 0,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
        child: Material(
          color: Color.alphaBlend(
            scheme.primaryContainer.withValues(alpha: .16),
            scheme.surfaceContainerLow,
          ),
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(28),
            side: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: .32),
              width: 0.7,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => state.playTrack(leadTrack, from: playList),
            child: Stack(
              children: [
                if (leadTrack.coverUrl.isNotEmpty)
                  Positioned.fill(
                    child: Opacity(
                      opacity: .14,
                      child: ImageFiltered(
                        imageFilter: ui.ImageFilter.blur(
                          sigmaX: 44,
                          sigmaY: 44,
                        ),
                        child: Cover(track: leadTrack, size: 220, radius: 0),
                      ),
                    ),
                  ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          tint.withValues(alpha: .08),
                          scheme.surfaceContainerLow.withValues(alpha: .90),
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        decoration: ShapeDecoration(
                          shape: RoundedSuperellipseBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
                          shadows: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: .22),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: ClipRSuperellipse(
                          borderRadius: BorderRadius.circular(20),
                          child: Cover(track: leadTrack, size: 116, radius: 0),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              tagLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(
                                    color: scheme.primary,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.4,
                                  ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              leadTrack.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(
                                    height: 1.18,
                                    fontWeight: FontWeight.w800,
                                  ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              [
                                leadTrack.artist,
                                if (leadTrack.album.isNotEmpty &&
                                    leadTrack.album != leadTrack.artist)
                                  leadTrack.album,
                              ].where((s) => s.isNotEmpty).join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 8,
                                ),
                                minimumSize: const Size(0, 36),
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: () => state.playTrack(
                                leadTrack,
                                from: playList,
                              ),
                              icon: const Icon(
                                Icons.play_arrow_rounded,
                                size: 18,
                              ),
                              label: Text(
                                isFreshDiscovery
                                    ? '立即试听'
                                    : (state.recent.isNotEmpty
                                          ? '继续'
                                          : '播放'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EditorialTrackSliver extends StatelessWidget {
  const _EditorialTrackSliver({
    required this.tracks,
    required this.state,
    this.playlist,
  });

  final List<Track> tracks;
  final MelodyState state;
  final List<Track>? playlist;

  @override
  Widget build(BuildContext context) {
    final playList = playlist ?? tracks;
    final width = MediaQuery.sizeOf(context).width;
    if (width >= 760 && tracks.length >= 2) {
      final rowCount = (tracks.length / 2).ceil();
      return SliverList.builder(
        itemCount: rowCount,
        itemBuilder: (context, rowIndex) {
          final leftIdx = rowIndex * 2;
          final rightIdx = leftIdx + 1;
          return Row(
            children: [
              Expanded(
                child: _EditorialTrackTile(
                  index: leftIdx,
                  track: tracks[leftIdx],
                  state: state,
                  playlist: playList,
                ),
              ),
              Expanded(
                child: rightIdx < tracks.length
                    ? _EditorialTrackTile(
                        index: rightIdx,
                        track: tracks[rightIdx],
                        state: state,
                        playlist: playList,
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          );
        },
      );
    }
    return SliverList.builder(
      itemCount: tracks.length,
      itemBuilder: (context, index) => _EditorialTrackTile(
        index: index,
        track: tracks[index],
        state: state,
        playlist: playList,
      ),
    );
  }
}

class _EditorialTrackTile extends StatelessWidget {
  const _EditorialTrackTile({
    required this.index,
    required this.track,
    required this.state,
    required this.playlist,
  });

  final int index;
  final Track track;
  final MelodyState state;
  final List<Track> playlist;

  String _formatDuration(Duration d) {
    if (d.inSeconds <= 0) return '';
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isCurrent = state.hasCurrent && state.current.id == track.id;
    final numStr = (index + 1).toString().padLeft(2, '0');
    final numColor = index < 3 ? scheme.primary : scheme.outline;
    final durText = _formatDuration(track.duration);

    return MotionPress(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        child: Material(
          color: isCurrent
              ? scheme.primaryContainer.withValues(alpha: .32)
              : Colors.transparent,
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => state.playTrack(track, from: playlist),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(
                children: [
                  SizedBox(
                    width: 28,
                    child: isCurrent
                        ? Icon(
                            state.playing
                                ? Icons.graphic_eq_rounded
                                : Icons.pause_circle_filled_rounded,
                            size: 18,
                            color: scheme.primary,
                          )
                        : Text(
                            numStr,
                            style: TextStyle(
                              fontFeatures: const [
                                ui.FontFeature.tabularFigures(),
                              ],
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: numColor,
                            ),
                          ),
                  ),
                  ClipRSuperellipse(
                    borderRadius: BorderRadius.circular(13),
                    child: Cover(track: track, size: 48, radius: 0),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: state.emphasisWeight,
                            color: isCurrent
                                ? scheme.primary
                                : scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            track.artist,
                            if (track.album.isNotEmpty &&
                                track.album != track.artist)
                              track.album,
                          ].where((s) => s.isNotEmpty).join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  if (durText.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(
                      durText,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant.withValues(alpha: .75),
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                  IconButton(
                    icon: const Icon(Icons.more_vert_rounded, size: 20),
                    onPressed: () => _trackActions(context, track),
                    tooltip: '更多操作',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EditorialPlaylistCard extends StatelessWidget {
  const _EditorialPlaylistCard({
    required this.playlist,
    this.badgeText,
    this.subtitleText,
  });

  final MusicPlaylist playlist;
  final String? badgeText;
  final String? subtitleText;

  @override
  Widget build(BuildContext context) {
    final state = MelodyScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final subtitle =
        subtitleText ??
        '${playlist.displayTrackCount} 首 · ${playlist.id.startsWith('local-') ? '本地' : '云端'}';

    return MotionPress(
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => PlaylistScreen(playlist: playlist)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: ClipRSuperellipse(
                borderRadius: BorderRadius.circular(22),
                child: playlist.coverUrl.isEmpty
                    ? ColoredBox(
                        color: scheme.secondaryContainer,
                        child: const Icon(Icons.queue_music_rounded, size: 40),
                      )
                    : ArtworkImage(
                        url: playlist.coverUrl,
                        size: 360,
                        fit: BoxFit.cover,
                        fallback: ColoredBox(
                          color: scheme.secondaryContainer,
                          child: const Icon(
                            Icons.queue_music_rounded,
                            size: 40,
                          ),
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              playlist.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                height: 1.25,
                fontWeight: state.emphasisWeight,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _CircularRevealClipper extends CustomClipper<Path> {
  const _CircularRevealClipper({required this.center, required this.radius});
  final Offset center;
  final double radius;

  @override
  Path getClip(Size size) =>
      Path()
        ..addOval(Rect.fromCircle(center: center, radius: math.max(0, radius)));

  @override
  bool shouldReclip(_CircularRevealClipper oldClipper) =>
      oldClipper.center != center || oldClipper.radius != radius;
}

class _SoftRippleWavePainter extends CustomPainter {
  const _SoftRippleWavePainter({
    required this.center,
    required this.maxRadius,
    required this.progress,
    required this.primaryColor,
    required this.tertiaryColor,
  });

  final Offset center;
  final double maxRadius;
  final double progress;
  final Color primaryColor;
  final Color tertiaryColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1.0) return;
    const ringCount = 3;
    for (var i = 0; i < ringCount; i++) {
      final delay = i * 0.11;
      final t = ((progress - delay) / (1.0 - delay)).clamp(0.0, 1.0);
      if (t <= 0 || t >= 1.0) continue;
      final curveValue = Curves.easeOutCubic.transform(t);
      final radius = curveValue * maxRadius;
      final fade = 1.0 - curveValue;
      final baseColor = Color.lerp(
        primaryColor,
        tertiaryColor,
        i / (ringCount - 1),
      )!;

      final fillPaint = Paint()
        ..style = PaintingStyle.fill
        ..color = baseColor.withValues(alpha: fade * 0.16);
      canvas.drawCircle(center, radius, fillPaint);

      final ringPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14.0 * fade + 2.0
        ..color = baseColor.withValues(alpha: fade * 0.45);
      canvas.drawCircle(center, radius, ringPaint);
    }
  }

  @override
  bool shouldRepaint(_SoftRippleWavePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.center != center;
}

double _calcMaxRippleRadius(Offset origin, Size size) {
  final dx = math.max(origin.dx, size.width - origin.dx);
  final dy = math.max(origin.dy, size.height - origin.dy);
  return math.sqrt(dx * dx + dy * dy) * 1.05;
}

/// 随心漫游 — M3 Expressive discovery sheet powered by unlistened tracks
/// (NetEase Personal FM + Similar Songs + Curated Playlists + New Releases).
class _SurpriseRecommendationScreen extends StatefulWidget {
  const _SurpriseRecommendationScreen({required this.state});

  final MelodyState state;

  @override
  State<_SurpriseRecommendationScreen> createState() =>
      _SurpriseRecommendationScreenState();
}

class _SurpriseRecommendationScreenState
    extends State<_SurpriseRecommendationScreen> {
  List<Track> _candidates = [];
  int _index = 0;
  int _direction = 1;
  double _dragDx = 0;
  bool _loadingFresh = false;
  bool _routeTransitionFinished = false;
  ModalRoute<dynamic>? _attachedRoute;
  AnimationStatusListener? _routeStatusListener;

  @override
  void initState() {
    super.initState();
    _buildCandidates();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (_attachedRoute != route) {
      if (_attachedRoute?.animation != null && _routeStatusListener != null) {
        _attachedRoute!.animation!.removeStatusListener(_routeStatusListener!);
      }
      _attachedRoute = route;
      final anim = route?.animation;
      if (anim == null || anim.status == AnimationStatus.completed) {
        _onRouteSettled();
      } else {
        _routeStatusListener = (status) {
          if (!mounted) return;
          if (status == AnimationStatus.completed) {
            _onRouteSettled();
          } else if (status == AnimationStatus.reverse &&
              _routeTransitionFinished) {
            setState(() => _routeTransitionFinished = false);
          }
        };
        anim.addStatusListener(_routeStatusListener!);
      }
    }
  }

  void _onRouteSettled() {
    if (_routeTransitionFinished) return;
    setState(() => _routeTransitionFinished = true);
    _loadFreshFromCloud(forceRefresh: widget.state.roamingTracks.length < 8);
  }

  @override
  void dispose() {
    if (_attachedRoute?.animation != null && _routeStatusListener != null) {
      _attachedRoute!.animation!.removeStatusListener(_routeStatusListener!);
    }
    super.dispose();
  }

  Set<String> _heardTrackIds() => <String>{
    ...widget.state.recent.map((t) => t.id),
    ...widget.state.cloudHistory.map((t) => t.id),
    ...widget.state.likedTrackIds,
    if (widget.state.hasCurrent) widget.state.current.id,
  };

  void _buildCandidates() {
    final heardIds = _heardTrackIds();
    final unheard = <Track>[];
    final fallbackHeard = <Track>[];
    final seen = <String>{};

    final sources = <Track>[
      ...widget.state.roamingTracks,
      ...widget.state.newReleases,
      ...widget.state.recommendations,
      for (final pl in widget.state.recommendedPlaylists) ...pl.tracks,
    ];

    for (final t in sources) {
      if (t.id.isEmpty || !seen.add(t.id)) continue;
      if (!heardIds.contains(t.id)) {
        unheard.add(t);
      } else {
        fallbackHeard.add(t);
      }
    }

    unheard.shuffle();
    fallbackHeard.shuffle();

    // Strictly prioritize unheard songs! Only pad with heard songs if we have
    // fewer than 5 unheard songs available locally before cloud fetch finishes.
    _candidates = [
      ...unheard,
      if (unheard.length < 5) ...fallbackHeard.take(8 - unheard.length),
    ];

    if (_candidates.isEmpty) {
      final any = <Track>[
        ...widget.state.recommendations,
        ...widget.state.newReleases,
        ...widget.state.recent,
      ];
      _candidates = any.isNotEmpty
          ? (List<Track>.of(any)..shuffle())
          : [
              const Track(
                id: 'demo-surprise',
                title: '探索无限音乐',
                artist: 'Sonorynth',
                album: 'Editorial',
                coverUrl: '',
                duration: Duration(minutes: 3, seconds: 30),
              ),
            ];
    }
    _index = 0;
  }

  Future<void> _loadFreshFromCloud({bool forceRefresh = false}) async {
    if (_loadingFresh) return;
    setState(() => _loadingFresh = true);
    try {
      final fresh = await widget.state.fetchRoamingTracks(
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      if (fresh.isNotEmpty) {
        final currentId = _candidates.isNotEmpty ? _current.id : '';
        final heardIds = _heardTrackIds();
        final merged = <Track>[];
        final seen = <String>{};
        for (final t in [
          ...fresh,
          ...widget.state.newReleases,
          ...widget.state.recommendations,
        ]) {
          if (t.id.isNotEmpty && !heardIds.contains(t.id) && seen.add(t.id)) {
            merged.add(t);
          }
        }
        if (merged.isNotEmpty) {
          setState(() {
            _candidates = merged;
            if (forceRefresh || currentId.isEmpty) {
              _index = 0;
            } else {
              final idx = _candidates.indexWhere((t) => t.id == currentId);
              _index = idx >= 0 ? idx : 0;
            }
          });
        }
      }
    } finally {
      if (mounted) setState(() => _loadingFresh = false);
    }
  }

  Track get _current => _candidates[_index % _candidates.length];

  String _discoveryBadgeFor(Track track) {
    if (widget.state.roamingTracks.any((t) => t.id == track.id)) {
      return '✨ 私人漫游 · 未听新声';
    }
    if (widget.state.newReleases.any((t) => t.id == track.id)) {
      return '🔥 新歌速递 · 鲜活上架';
    }
    if (!widget.state.recent.any((t) => t.id == track.id)) {
      return '🎧 猜你喜欢 · 相似曲风';
    }
    return '🎵 漫游精选';
  }

  void _go(int delta) {
    if (_candidates.length < 2) return;
    HapticFeedback.selectionClick();
    setState(() {
      _direction = delta.sign == 0 ? 1 : delta.sign;
      _index = (_index + delta) % _candidates.length;
      if (_index < 0) _index += _candidates.length;
      _dragDx = 0;
    });
  }

  void _reshuffle() {
    HapticFeedback.mediumImpact();
    setState(() {
      _direction = 1;
      _buildCandidates();
    });
    _loadFreshFromCloud(forceRefresh: true);
  }

  void _playCurrent() {
    widget.state.playTrack(_current, from: _candidates);
    Navigator.of(context).pop();
  }

  void _toggleLike() {
    widget.state.toggleLike(_current);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final track = _current;
    final isLiked = widget.state.likedTrackIds.contains(track.id);
    final tint = Color(track.seedColor);
    final size = MediaQuery.sizeOf(context);
    final isLandscape = size.width >= 580 && size.width > size.height * 1.15;
    final coverSize = isLandscape
        ? math.min(size.height * 0.62, math.min(size.width * 0.36, 260.0))
        : math.min(size.width - 56, 340.0);
    final upNext = [
      for (var i = 1; i <= math.min(6, _candidates.length - 1); i++)
        _candidates[(_index + i) % _candidates.length],
    ];

    return Scaffold(
      backgroundColor: scheme.surface,
      body: Stack(
        children: [
          // Ambient backdrop: uses lightweight radial gradient during route
          // open/close transitions to avoid 60px blur rasterization jank, and
          // switches to cached blurred thumbnail once settled.
          Positioned.fill(
            child: RepaintBoundary(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 420),
                child: KeyedSubtree(
                  key: ValueKey('bg-${track.id}-$_index'),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: const Alignment(0, -0.25),
                            radius: 1.15,
                            colors: [
                              Color.lerp(scheme.surface, tint, .42)!,
                              Color.lerp(scheme.surface, tint, .18)!,
                              scheme.surface,
                            ],
                            stops: const [0.0, 0.55, 1.0],
                          ),
                        ),
                      ),
                      if (_routeTransitionFinished && track.coverUrl.isNotEmpty)
                        Opacity(
                          opacity: .42,
                          child: ImageFiltered(
                            imageFilter: ui.ImageFilter.blur(
                              sigmaX: 28,
                              sigmaY: 28,
                            ),
                            child: ArtworkImage(
                              url: track.coverUrl,
                              size: 160,
                              fit: BoxFit.cover,
                              fallback: const SizedBox.expand(),
                            ),
                          ),
                        ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              scheme.surface.withValues(alpha: .18),
                              scheme.surface.withValues(alpha: .68),
                              scheme.surface,
                            ],
                            stops: const [0, .58, .92],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                // Top bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: '关闭',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.keyboard_arrow_down_rounded),
                      ),
                      const Spacer(),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '随心漫游',
                            style: text.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            _loadingFresh ? '正在探测未听新声...' : '优先推荐你未听过的好歌',
                            style: text.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: '换一批新歌',
                        onPressed: _reshuffle,
                        icon: _loadingFresh
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.autorenew_rounded),
                      ),
                    ],
                  ),
                ),
                if (isLandscape)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 4, 24, 14),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 5,
                            child: Center(
                              child: GestureDetector(
                                onTap: _playCurrent,
                                onHorizontalDragUpdate: (d) =>
                                    setState(() => _dragDx += d.delta.dx),
                                onHorizontalDragEnd: (d) {
                                  final v = d.primaryVelocity ?? 0;
                                  if (_dragDx < -60 || v < -500) {
                                    _go(1);
                                  } else if (_dragDx > 60 || v > 500) {
                                    _go(-1);
                                  } else {
                                    setState(() => _dragDx = 0);
                                  }
                                },
                                child: AnimatedSlide(
                                  offset: Offset(_dragDx / coverSize * .5, 0),
                                  duration: Duration(
                                    milliseconds: _dragDx == 0 ? 280 : 0,
                                  ),
                                  curve: Curves.easeOutBack,
                                  child: Container(
                                    key: ValueKey('${track.id}-$_index'),
                                    decoration: ShapeDecoration(
                                      shape: RoundedSuperellipseBorder(
                                        borderRadius: BorderRadius.circular(36),
                                      ),
                                      shadows: [
                                        BoxShadow(
                                          color: tint.withValues(alpha: .35),
                                          blurRadius: 36,
                                          offset: const Offset(0, 14),
                                        ),
                                      ],
                                    ),
                                    child: ClipRSuperellipse(
                                      borderRadius: BorderRadius.circular(36),
                                      child: Cover(
                                        track: track,
                                        size: coverSize,
                                        radius: 0,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 20),
                          Expanded(
                            flex: 7,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.primaryContainer.withValues(
                                      alpha: .68,
                                    ),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(
                                    _discoveryBadgeFor(track),
                                    style: text.labelSmall?.copyWith(
                                      color: scheme.onPrimaryContainer,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  track.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: text.headlineSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    height: 1.15,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  [
                                    track.artist,
                                    if (track.album.isNotEmpty &&
                                        track.album != track.artist)
                                      track.album,
                                  ].where((s) => s.isNotEmpty).join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: text.titleMedium?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Row(
                                  children: [
                                    _SurpriseRoundButton(
                                      tooltip: '换一首',
                                      icon: Icons.skip_next_rounded,
                                      background:
                                          scheme.surfaceContainerHighest,
                                      foreground: scheme.onSurface,
                                      onPressed: () => _go(1),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: SizedBox(
                                        height: 58,
                                        child: FilledButton.icon(
                                          style: FilledButton.styleFrom(
                                            shape: RoundedSuperellipseBorder(
                                              borderRadius:
                                                  BorderRadius.circular(24),
                                            ),
                                            textStyle: text.titleMedium
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                          onPressed: _playCurrent,
                                          icon: const Icon(
                                            Icons.play_arrow_rounded,
                                            size: 26,
                                          ),
                                          label: const Text('播放这首'),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    _SurpriseRoundButton(
                                      tooltip: isLiked ? '已喜欢' : '加入喜欢',
                                      icon: isLiked
                                          ? Icons.favorite_rounded
                                          : Icons.favorite_border_rounded,
                                      background: isLiked
                                          ? scheme.tertiaryContainer
                                          : scheme.surfaceContainerHighest,
                                      foreground: isLiked
                                          ? scheme.onTertiaryContainer
                                          : scheme.onSurface,
                                      onPressed: _toggleLike,
                                    ),
                                  ],
                                ),
                                if (upNext.isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  SizedBox(
                                    height: 50,
                                    child: ListView.separated(
                                      scrollDirection: Axis.horizontal,
                                      itemCount: upNext.length,
                                      separatorBuilder: (_, _) =>
                                          const SizedBox(width: 8),
                                      itemBuilder: (context, i) =>
                                          GestureDetector(
                                            onTap: () => _go(i + 1),
                                            child: ClipRSuperellipse(
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                              child: Cover(
                                                track: upNext[i],
                                                size: 50,
                                                radius: 0,
                                              ),
                                            ),
                                          ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else ...[
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final hero = math.min(coverSize, box.maxHeight * .54);
                        return Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            // Discovery source badge
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.primaryContainer.withValues(
                                  alpha: .68,
                                ),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                _discoveryBadgeFor(track),
                                style: text.labelSmall?.copyWith(
                                  color: scheme.onPrimaryContainer,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            // Hero cover: swipe horizontally to browse.
                            GestureDetector(
                              onTap: _playCurrent,
                              onHorizontalDragUpdate: (d) =>
                                  setState(() => _dragDx += d.delta.dx),
                              onHorizontalDragEnd: (d) {
                                final v = d.primaryVelocity ?? 0;
                                if (_dragDx < -60 || v < -500) {
                                  _go(1);
                                } else if (_dragDx > 60 || v > 500) {
                                  _go(-1);
                                } else {
                                  setState(() => _dragDx = 0);
                                }
                              },
                              child: AnimatedSlide(
                                offset: Offset(_dragDx / hero * .5, 0),
                                duration: Duration(
                                  milliseconds: _dragDx == 0 ? 280 : 0,
                                ),
                                curve: Curves.easeOutBack,
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 420),
                                  switchInCurve: Curves.easeOutCubic,
                                  switchOutCurve: Curves.easeInCubic,
                                  transitionBuilder: (child, anim) {
                                    final incoming =
                                        child.key ==
                                        ValueKey('${track.id}-$_index');
                                    final dx =
                                        (incoming ? .35 : -.35) * _direction;
                                    return FadeTransition(
                                      opacity: anim,
                                      child: SlideTransition(
                                        position: Tween(
                                          begin: Offset(dx, 0),
                                          end: Offset.zero,
                                        ).animate(anim),
                                        child: ScaleTransition(
                                          scale: Tween(
                                            begin: .88,
                                            end: 1.0,
                                          ).animate(anim),
                                          child: child,
                                        ),
                                      ),
                                    );
                                  },
                                  child: Container(
                                    key: ValueKey('${track.id}-$_index'),
                                    decoration: ShapeDecoration(
                                      shape: RoundedSuperellipseBorder(
                                        borderRadius: BorderRadius.circular(44),
                                      ),
                                      shadows: [
                                        BoxShadow(
                                          color: tint.withValues(alpha: .35),
                                          blurRadius: 48,
                                          offset: const Offset(0, 20),
                                        ),
                                      ],
                                    ),
                                    child: ClipRSuperellipse(
                                      borderRadius: BorderRadius.circular(44),
                                      child: Cover(
                                        track: track,
                                        size: hero,
                                        radius: 0,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 22),
                            // Title + artist
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 32,
                              ),
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 260),
                                child: Column(
                                  key: ValueKey('meta-${track.id}-$_index'),
                                  children: [
                                    Text(
                                      track.title,
                                      maxLines: 2,
                                      textAlign: TextAlign.center,
                                      overflow: TextOverflow.ellipsis,
                                      style: text.headlineSmall?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        height: 1.15,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      [
                                        track.artist,
                                        if (track.album.isNotEmpty &&
                                            track.album != track.artist)
                                          track.album,
                                      ].where((s) => s.isNotEmpty).join(' · '),
                                      maxLines: 1,
                                      textAlign: TextAlign.center,
                                      overflow: TextOverflow.ellipsis,
                                      style: text.titleMedium?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  // Expressive control row: skip · big pill play · like
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                    child: Row(
                      children: [
                        _SurpriseRoundButton(
                          tooltip: '换一首',
                          icon: Icons.skip_next_rounded,
                          background: scheme.surfaceContainerHighest,
                          foreground: scheme.onSurface,
                          onPressed: () => _go(1),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: SizedBox(
                            height: 72,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                shape: RoundedSuperellipseBorder(
                                  borderRadius: BorderRadius.circular(28),
                                ),
                                textStyle: text.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              onPressed: _playCurrent,
                              icon: const Icon(
                                Icons.play_arrow_rounded,
                                size: 30,
                              ),
                              label: const Text('播放这首'),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        _SurpriseRoundButton(
                          tooltip: isLiked ? '已喜欢' : '加入喜欢',
                          icon: isLiked
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          background: isLiked
                              ? scheme.tertiaryContainer
                              : scheme.surfaceContainerHighest,
                          foreground: isLiked
                              ? scheme.onTertiaryContainer
                              : scheme.onSurface,
                          onPressed: _toggleLike,
                        ),
                      ],
                    ),
                  ),
                  if (upNext.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
                      child: Row(
                        children: [
                          Text(
                            '接下来漫游',
                            style: text.labelLarge?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '左右滑动封面或点击切换',
                            style: text.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant.withValues(
                                alpha: .7,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: 64,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        itemCount: upNext.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 10),
                        itemBuilder: (context, i) => MotionPress(
                          child: GestureDetector(
                            onTap: () => _go(i + 1),
                            child: ClipRSuperellipse(
                              borderRadius: BorderRadius.circular(18),
                              child: Cover(
                                track: upNext[i],
                                size: 64,
                                radius: 0,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SurpriseRoundButton extends StatelessWidget {
  const _SurpriseRoundButton({
    required this.tooltip,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.onPressed,
  });
  final String tooltip;
  final IconData icon;
  final Color background;
  final Color foreground;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 72,
    child: IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: background,
        foregroundColor: foreground,
        shape: const CircleBorder(),
      ),
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
        child: Icon(icon, key: ValueKey(icon), size: 28),
      ),
    ),
  );
}

void _openSurpriseRecommendation(
  BuildContext context,
  MelodyState state, {
  Offset? origin,
}) {
  Offset resolvedOrigin = origin ?? Offset.zero;
  if (origin == null) {
    try {
      final box = context.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) {
        resolvedOrigin = box.localToGlobal(box.size.center(Offset.zero));
      } else {
        final size = MediaQuery.sizeOf(context);
        resolvedOrigin = Offset(size.width / 2, size.height * 0.35);
      }
    } catch (_) {
      final size = MediaQuery.sizeOf(context);
      resolvedOrigin = Offset(size.width / 2, size.height * 0.35);
    }
  }

  Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: const Duration(milliseconds: 480),
      reverseTransitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (_, _, _) => _SurpriseRecommendationScreen(state: state),
      transitionsBuilder: (context, animation, _, child) {
        if (animation.status == AnimationStatus.completed) {
          return child;
        }
        final size = MediaQuery.sizeOf(context);
        final maxRadius = _calcMaxRippleRadius(resolvedOrigin, size);
        final scheme = Theme.of(context).colorScheme;
        return AnimatedBuilder(
          animation: animation,
          child: RepaintBoundary(child: child),
          builder: (context, cachedChild) {
            final isReverse = animation.status == AnimationStatus.reverse;
            final revealValue = isReverse
                ? Curves.easeInCubic.transform(animation.value)
                : Curves.easeOutCubic.transform(animation.value);
            return Stack(
              children: [
                if (!isReverse)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _SoftRippleWavePainter(
                          center: resolvedOrigin,
                          maxRadius: maxRadius,
                          progress: animation.value,
                          primaryColor: scheme.primary,
                          tertiaryColor: scheme.tertiary,
                        ),
                      ),
                    ),
                  ),
                ClipPath(
                  clipper: _CircularRevealClipper(
                    center: resolvedOrigin,
                    radius: revealValue * maxRadius,
                  ),
                  child: cachedChild,
                ),
              ],
            );
          },
        );
      },
    ),
  );
}

class _HomeQuickChip extends StatelessWidget {
  const _HomeQuickChip({
    required this.title,
    required this.leading,
    required this.onTap,
  });

  final String title;
  final Widget leading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final state = MelodyScope.of(context);

    return MotionPress(
      child: Material(
        color: scheme.surfaceContainerLow,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(99),
          side: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: .32),
            width: 0.6,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 13, 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                leading,
                const SizedBox(width: 7),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: state.emphasisWeight,
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HomeQuickStrip extends StatelessWidget {
  const _HomeQuickStrip({required this.state});
  final MelodyState state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final primaryLikedPlaylistId = state.cloudPlaylists.isNotEmpty
        ? state.cloudPlaylists.first.id
        : null;

    final chips = <Widget>[
      _HomeQuickChip(
        title: '我喜欢的音乐',
        leading: Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: scheme.primary.withValues(alpha: .16),
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.favorite_rounded,
            size: 14,
            color: scheme.primary,
          ),
        ),
        onTap: () => _openLiked(context, state),
      ),
      _HomeQuickChip(
        title: '最近播放',
        leading: Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: scheme.secondary.withValues(alpha: .16),
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.history_rounded,
            size: 14,
            color: scheme.secondary,
          ),
        ),
        onTap: () => _openTrackCollection(
          context,
          title: '最近播放',
          tracks: state.recent,
          emptyMessage: '还没有播放历史',
        ),
      ),
    ];

    final candidates = <MusicPlaylist>[
      ...state.playlists,
      ...state.cloudPlaylists.where((pl) => pl.id != primaryLikedPlaylistId),
      ...state.recommendedPlaylists,
    ];
    final seenIds = <String>{};
    var addedPlaylists = 0;
    for (final pl in candidates) {
      if (addedPlaylists >= 4) break;
      if (!seenIds.add(pl.id)) continue;
      addedPlaylists++;
      chips.add(
        _HomeQuickChip(
          title: pl.name,
          leading: pl.coverUrl.isNotEmpty
              ? ClipRSuperellipse(
                  borderRadius: BorderRadius.circular(7),
                  child: Cover(
                    track: Track(
                      id: '',
                      title: pl.name,
                      artist: '',
                      album: '',
                      coverUrl: pl.coverUrl,
                      duration: Duration.zero,
                    ),
                    size: 24,
                    radius: 0,
                  ),
                )
              : Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Icon(
                    Icons.queue_music_rounded,
                    size: 14,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => PlaylistScreen(playlist: pl)),
          ),
        ),
      );
    }

    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: chips.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, index) => chips[index],
      ),
    );
  }
}

class _SpotifyPlaylistCard extends StatelessWidget {
  const _SpotifyPlaylistCard({required this.playlist, this.subtitle});
  final MusicPlaylist playlist;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final state = MelodyScope.of(context);
    final scheme = Theme.of(context).colorScheme;

    return SizedBox(
      width: 148,
      child: MotionPress(
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => PlaylistScreen(playlist: playlist),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 148,
                height: 148,
                child: Cover(
                  track: Track(
                    id: '',
                    title: playlist.name,
                    artist: '',
                    album: '',
                    coverUrl: playlist.coverUrl,
                    duration: Duration.zero,
                  ),
                  size: 148,
                  radius: 18,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                playlist.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: state.emphasisWeight,
                  height: 1.25,
                ),
              ),
              if (subtitle != null || playlist.displayTrackCount > 0) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle ?? '${playlist.displayTrackCount} 首',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

String _spotifyGreeting() {
  final hour = DateTime.now().hour;
  if (hour >= 5 && hour < 12) return '早上好';
  if (hour >= 12 && hour < 18) return '下午好';
  if (hour >= 18 && hour < 22) return '晚上好';
  return '夜深了';
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  // Preserved for distribution compatibility check: subtitle: 'SONORYNTH'

  @override
  Widget build(BuildContext context) {
    final state = MelodyScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final continueTracks = state.recent.isEmpty ? state.queue : state.recent;
    final recentIds = state.recent.map((t) => t.id).toSet();
    final discoveryPool = <Track>[
      ...state.roamingTracks,
      ...state.recommendations,
      ...state.newReleases,
    ];
    Track? unheardPick;
    for (final t in discoveryPool) {
      if (!recentIds.contains(t.id) &&
          (!state.hasCurrent || state.current.id != t.id)) {
        unheardPick = t;
        break;
      }
    }
    final leadTrack =
        unheardPick ??
        (state.recommendations.isNotEmpty
            ? state.recommendations.first
            : (continueTracks.isNotEmpty
                  ? continueTracks.first
                  : (state.hasCurrent ? state.current : null)));
    final isFreshHero = unheardPick != null;
    final featuredTracks = state.recommendations.isNotEmpty
        ? state.recommendations
              .where((t) => t.id != leadTrack?.id)
              .take(6)
              .toList()
        : continueTracks.take(6).toList();

    return CustomScrollView(
      key: const PageStorageKey('home-scroll'),
      slivers: [
        SliverToBoxAdapter(
          child: PageTitle(
            _spotifyGreeting(),
            actions: [
              Builder(
                builder: (btnCtx) {
                  return Material(
                    color: scheme.secondaryContainer.withValues(alpha: .85),
                    borderRadius: BorderRadius.circular(99),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(99),
                      onTap: () {
                        Offset? origin;
                        try {
                          final box = btnCtx.findRenderObject() as RenderBox?;
                          if (box != null && box.hasSize) {
                            origin = box.localToGlobal(
                              box.size.center(Offset.zero),
                            );
                          }
                        } catch (_) {}
                        _openSurpriseRecommendation(
                          context,
                          state,
                          origin: origin,
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.radar_rounded,
                              size: 16,
                              color: scheme.onSecondaryContainer,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              '随心漫游',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: state.emphasisWeight,
                                color: scheme.onSecondaryContainer,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
              if (!state.floatingNavigationBar) ...[
                const SizedBox(width: 4),
                IconButton(
                  tooltip: '设置',
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const SettingsScreen()),
                  ),
                  icon: const Icon(Icons.settings_rounded),
                ),
              ],
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 12),
            child: _HomeQuickStrip(state: state),
          ),
        ),
        if (leadTrack != null)
          SliverToBoxAdapter(
            child: _HomeHeroStage(
              leadTrack: leadTrack,
              state: state,
              isFreshDiscovery: isFreshHero,
              playlist: isFreshHero
                  ? (discoveryPool.isNotEmpty
                        ? discoveryPool
                        : state.recommendations)
                  : (continueTracks.isNotEmpty
                        ? continueTracks
                        : state.recommendations),
            ),
          ),
        if (state.recommendedPlaylists.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: SectionHeader(
              '为你推荐歌单',
              action: '全部 (${state.recommendedPlaylists.length})',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => PlaylistCollectionScreen(
                    playlists: state.recommendedPlaylists,
                    title: '为你推荐歌单',
                  ),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 214,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: state.recommendedPlaylists.length.clamp(0, 6),
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (context, index) => _SpotifyPlaylistCard(
                  playlist: state.recommendedPlaylists[index],
                ),
              ),
            ),
          ),
        ],
        if (featuredTracks.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: SectionHeader(
              '每日私人精选',
              action: '播放全部',
              onTap: () {
                final recs = state.recommendations.isNotEmpty
                    ? state.recommendations
                    : continueTracks;
                _playAll(state, recs);
              },
            ),
          ),
          _EditorialTrackSliver(
            tracks: featuredTracks,
            state: state,
            playlist: featuredTracks,
          ),
        ],
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const ListeningStatsScreen(),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.equalizer_rounded,
                      color: scheme.primary,
                      size: 16,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '本周已听 ${state.stats.weekLabel}',
                              style: TextStyle(
                                fontWeight: state.emphasisWeight,
                                color: scheme.onSurface,
                              ),
                            ),
                            TextSpan(
                              text:
                                  ' · 连续 ${state.stats.streakDays} 天 · 累计 ${state.stats.totalPlays} 次',
                              style: TextStyle(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(height: _shellBottomClearance(context, state)),
        ),
      ],
    );
  }
}

class WeeklyListeningCard extends StatelessWidget {
  const WeeklyListeningCard({super.key, required this.state});
  final MelodyState state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shape = M3ContentShape.values[state.cardShape('weekly_listening', 4)];
    final border = _m3ContentBorder(shape);
    final week = state.stats.currentWeek;
    final maxSeconds = week.fold<int>(
      1,
      (value, day) => day.seconds > value ? day.seconds : value,
    );
    return MotionEntrance(
      order: 3,
      child: MotionPress(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Card(
            color: scheme.surfaceContainerLow,
            shape: border,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              customBorder: border,
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ListeningStatsScreen()),
              ),
              onLongPress: () => _editCardShape(
                context,
                state,
                'weekly_listening',
                title: '本周聆听形状',
              ),
              child: Padding(
                padding: _m3ShapeSafePadding(shape, vertical: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.equalizer_rounded, color: scheme.primary),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '本周聆听',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        Flexible(
                          child: Text(
                            '${state.stats.streakDays} 天连续',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        state.stats.weekLabel,
                        style: Theme.of(context).textTheme.displaySmall,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '今天 ${state.stats.todayLabel} · ${state.stats.todayPlays} 次播放',
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 72,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (final day in week)
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  AnimatedContainer(
                                    duration: const Duration(milliseconds: 420),
                                    curve: Curves.easeOutCubic,
                                    width: 12,
                                    height: 6 + 42 * day.seconds / maxSeconds,
                                    decoration: BoxDecoration(
                                      color: day.isToday
                                          ? scheme.primary
                                          : scheme.secondary.withValues(
                                              alpha: .58,
                                            ),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    day.label,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: day.isToday
                                              ? scheme.primary
                                              : scheme.onSurfaceVariant,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      '本周 ${state.stats.weekPlays} 次播放 · 累计 ${state.stats.totalPlays} 次',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GenreItem {
  const _GenreItem({
    required this.name,
    required this.cat,
    required this.subtitle,
    required this.icon,
    required this.gradientColors,
  });
  final String name;
  final String cat;
  final String subtitle;
  final IconData icon;
  final List<Color> gradientColors;
}

const _kSpotifyGenres = [
  _GenreItem(
    name: '华语流行',
    cat: '华语',
    subtitle: 'MANDOPOP',
    icon: Icons.music_note_rounded,
    gradientColors: [Color(0xFF8B2635), Color(0xFF43131E)],
  ),
  _GenreItem(
    name: '欧美风潮',
    cat: '欧美',
    subtitle: 'WESTERN POP',
    icon: Icons.album_rounded,
    gradientColors: [Color(0xFF1F4E78), Color(0xFF0F263C)],
  ),
  _GenreItem(
    name: '摇滚力量',
    cat: '摇滚',
    subtitle: 'ROCK & INDIE',
    icon: Icons.electric_bolt_rounded,
    gradientColors: [Color(0xFF7C321D), Color(0xFF3D170D)],
  ),
  _GenreItem(
    name: '慢调民谣',
    cat: '民谣',
    subtitle: 'ACOUSTIC FOLK',
    icon: Icons.grass_rounded,
    gradientColors: [Color(0xFF285943), Color(0xFF122C20)],
  ),
  _GenreItem(
    name: '律动说唱',
    cat: '说唱',
    subtitle: 'HIP-HOP & RAP',
    icon: Icons.mic_external_on_rounded,
    gradientColors: [Color(0xFF6B4C1B), Color(0xFF35240B)],
  ),
  _GenreItem(
    name: '电子迷幻',
    cat: '电子',
    subtitle: 'SYNTH & EDM',
    icon: Icons.surround_sound_rounded,
    gradientColors: [Color(0xFF47297B), Color(0xFF21123B)],
  ),
  _GenreItem(
    name: '沉浸古风',
    cat: '古风',
    subtitle: 'ORIENTAL',
    icon: Icons.spa_rounded,
    gradientColors: [Color(0xFF1E5D59), Color(0xFF0E2D2B)],
  ),
  _GenreItem(
    name: '经典爵士',
    cat: '爵士',
    subtitle: 'JAZZ LOUNGE',
    icon: Icons.nightlife_rounded,
    gradientColors: [Color(0xFF642B47), Color(0xFF301322)],
  ),
  _GenreItem(
    name: '治愈轻音',
    cat: '轻音乐',
    subtitle: 'AMBIENT & CHILL',
    icon: Icons.waves_rounded,
    gradientColors: [Color(0xFF2B4C6F), Color(0xFF142436)],
  ),
  _GenreItem(
    name: '经典怀旧',
    cat: '怀旧',
    subtitle: 'RETRO CLASSICS',
    icon: Icons.radio_rounded,
    gradientColors: [Color(0xFF5D4037), Color(0xFF2C1E19)],
  ),
];

/// M3 Expressive category tile with harmonized dark gradient and tilted cover preview.
class _SpotifyGenreCard extends StatelessWidget {
  const _SpotifyGenreCard({
    required this.genre,
    required this.index,
    required this.onTap,
    this.coverUrl,
  });
  final _GenreItem genre;
  final int index;
  final VoidCallback onTap;
  final String? coverUrl;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c0 = Color.lerp(
      genre.gradientColors[0],
      scheme.primaryContainer,
      .26,
    )!;
    final c1 = Color.lerp(
      genre.gradientColors[1],
      scheme.surfaceContainerLow,
      .32,
    )!;
    final ShapeBorder iconShape = index.isEven
        ? const CircleBorder()
        : RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(18));
    final hasCover = coverUrl != null && coverUrl!.trim().isNotEmpty;

    return MotionPress(
      child: Material(
        color: Colors.transparent,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: Colors.white.withValues(alpha: .08),
            width: 0.6,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [c0, c1],
            ),
          ),
          child: InkWell(
            onTap: onTap,
            child: Stack(
              children: [
                if (hasCover)
                  Positioned(
                    right: -10,
                    bottom: -12,
                    child: Transform.rotate(
                      angle: 0.26,
                      child: Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: .36),
                              blurRadius: 12,
                              offset: const Offset(-2, 4),
                            ),
                          ],
                        ),
                        child: Cover(
                          track: Track(
                            id: 'genre-$index',
                            title: genre.name,
                            artist: '',
                            album: '',
                            coverUrl: coverUrl ?? '',
                            duration: Duration.zero,
                          ),
                          size: 72,
                          radius: 14,
                        ),
                      ),
                    ),
                  )
                else
                  Positioned(
                    right: -16,
                    bottom: -16,
                    child: Container(
                      width: 86,
                      height: 86,
                      decoration: ShapeDecoration(
                        color: Colors.white.withValues(alpha: .10),
                        shape: iconShape,
                      ),
                      alignment: const Alignment(-.25, -.25),
                      child: Icon(
                        genre.icon,
                        size: 32,
                        color: Colors.white.withValues(alpha: .88),
                      ),
                    ),
                  ),
                Positioned(
                  top: 14,
                  left: 16,
                  right: 60,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        genre.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              height: 1.2,
                            ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        genre.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 9.5,
                          letterSpacing: 0.9,
                          fontWeight: FontWeight.w700,
                          color: Colors.white.withValues(alpha: .64),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class CategoryPlaylistsScreen extends StatefulWidget {
  const CategoryPlaylistsScreen({
    super.key,
    required this.category,
    required this.categoryName,
  });

  final String category;
  final String categoryName;

  @override
  State<CategoryPlaylistsScreen> createState() =>
      _CategoryPlaylistsScreenState();
}

class _CategoryPlaylistsScreenState extends State<CategoryPlaylistsScreen> {
  Future<List<MusicPlaylist>>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = MelodyScope.of(context);
    _future ??= state.fetchCategoryPlaylists(widget.category);
  }

  @override
  Widget build(BuildContext context) {
    final state = MelodyScope.of(context);
    final width = MediaQuery.sizeOf(context).width;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.categoryName),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: () {
              final s = MelodyScope.of(context);
              setState(() {
                _future = s.fetchCategoryPlaylists(
                  widget.category,
                  forceRefresh: true,
                );
              });
            },
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: FutureBuilder<List<MusicPlaylist>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: MorphingLoadingIndicator());
          }
          final list = snapshot.data ?? const [];
          if (list.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.music_off_rounded,
                    size: 48,
                    color: Colors.grey,
                  ),
                  const SizedBox(height: 12),
                  Text('暂未获取到「${widget.categoryName}」歌单'),
                  const SizedBox(height: 12),
                  FilledButton.tonal(
                    onPressed: () {
                      final s = MelodyScope.of(context);
                      setState(() {
                        _future = s.fetchCategoryPlaylists(
                          widget.category,
                          forceRefresh: true,
                        );
                      });
                    },
                    child: const Text('重试'),
                  ),
                ],
              ),
            );
          }

          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.all(16),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: width >= 960
                        ? 4
                        : width >= 620
                        ? 3
                        : 2,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 18,
                    childAspectRatio: 0.78,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, index) =>
                        _EditorialPlaylistCard(playlist: list[index]),
                    childCount: list.length,
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(height: _shellBottomClearance(context, state)),
              ),
            ],
          );
        },
      ),
    );
  }
}

class ExploreScreen extends StatefulWidget {
  const ExploreScreen({super.key});
  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

enum _SearchFilterMode { all, artist, album }

class _ExploreScreenState extends State<ExploreScreen> {
  final controller = TextEditingController();
  final _searchFocusNode = FocusNode();
  _SearchFilterMode _filterMode = _SearchFilterMode.all;
  String? _selectedArtistChip;
  bool _searchActive = false;

  @override
  void initState() {
    super.initState();
    _searchFocusNode.addListener(_onFocusChange);
  }

  void _onFocusChange() {
    if (!mounted) return;
    if (_searchFocusNode.hasFocus && !_searchActive) {
      setState(() => _searchActive = true);
    }
  }

  @override
  void dispose() {
    _searchFocusNode.removeListener(_onFocusChange);
    controller.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _syncControllerWithState(MelodyState state) {
    final target = state.searchKeyword;
    if (controller.text != target && !_searchFocusNode.hasFocus) {
      controller.value = TextEditingValue(
        text: target,
        selection: TextSelection.collapsed(offset: target.length),
      );
      _filterMode = _SearchFilterMode.all;
      _selectedArtistChip = null;
      if (target.isNotEmpty) {
        _searchActive = false;
      }
    }
  }

  void _executeSearch(MelodyState state, String rawQuery) {
    final q = rawQuery.trim();
    controller.value = TextEditingValue(
      text: q,
      selection: TextSelection.collapsed(offset: q.length),
    );
    _searchFocusNode.unfocus();
    setState(() {
      _searchActive = false;
      _filterMode = _SearchFilterMode.all;
      _selectedArtistChip = null;
    });
    state.search(q);
  }

  void _clearSearch(MelodyState state) {
    controller.clear();
    _searchFocusNode.unfocus();
    setState(() {
      _searchActive = false;
      _filterMode = _SearchFilterMode.all;
      _selectedArtistChip = null;
    });
    state.search('');
  }

  List<String> _extractTopArtists(List<Track> tracks, String query) {
    final counts = <String, int>{};
    final qLower = query.trim().toLowerCase();
    for (final track in tracks) {
      final parts = track.artist
          .split(
            RegExp(r'\s*(?:[/、&,，]|feat\.?|ft\.?)\s*', caseSensitive: false),
          )
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty && s != '未知艺术家');
      for (final p in parts) {
        counts[p] = (counts[p] ?? 0) + 1;
      }
    }
    final sorted = counts.entries.toList()
      ..sort((a, b) {
        final aExact = a.key.toLowerCase() == qLower ? 1 : 0;
        final bExact = b.key.toLowerCase() == qLower ? 1 : 0;
        if (aExact != bExact) return bExact.compareTo(aExact);
        return b.value.compareTo(a.value);
      });
    return sorted.take(5).map((e) => e.key).toList();
  }

  @override
  Widget build(BuildContext context) {
    final state = MelodyScope.of(context);
    _syncControllerWithState(state);
    final scheme = Theme.of(context).colorScheme;
    final tags = state.hotSearches.take(8).toList();
    final width = MediaQuery.sizeOf(context).width;
    final newSongs = state.newReleases.isNotEmpty
        ? state.newReleases
        : (state.recommendations.length > 6
              ? state.recommendations.skip(6).toList()
              : state.recommendations);
    final coverPool = <String>[
      for (final pl in state.recommendedPlaylists)
        if (pl.coverUrl.isNotEmpty) pl.coverUrl,
      for (final pl in state.topLists)
        if (pl.coverUrl.isNotEmpty) pl.coverUrl,
    ];

    final activeQuery = state.searchKeyword.trim();
    final allResults = state.searchResults;
    final hasActiveSearch =
        state.searching || activeQuery.isNotEmpty || allResults.isNotEmpty;
    final showSuggestions =
        _searchActive && !state.searching && activeQuery.isEmpty;

    final qLower = activeQuery.toLowerCase();
    final artistMatched = qLower.isEmpty
        ? allResults
        : allResults
              .where((t) => t.artist.toLowerCase().contains(qLower))
              .toList();
    final albumMatched = qLower.isEmpty
        ? allResults
        : allResults
              .where((t) => t.album.toLowerCase().contains(qLower))
              .toList();
    final topArtists = _extractTopArtists(allResults, activeQuery);

    List<Track> filteredResults = switch (_filterMode) {
      _SearchFilterMode.all => allResults,
      _SearchFilterMode.artist =>
        artistMatched.isNotEmpty ? artistMatched : allResults,
      _SearchFilterMode.album =>
        albumMatched.isNotEmpty ? albumMatched : allResults,
    };
    if (_selectedArtistChip != null) {
      final targetArtist = _selectedArtistChip!.toLowerCase();
      final byChip = filteredResults
          .where((t) => t.artist.toLowerCase().contains(targetArtist))
          .toList();
      if (byChip.isNotEmpty) {
        filteredResults = byChip;
      }
    }

    return CustomScrollView(
      key: const PageStorageKey('explore-scroll'),
      slivers: [
        SliverToBoxAdapter(
          child: PageTitle(
            '探索',
            actions: [
              if (hasActiveSearch || showSuggestions)
                TextButton.icon(
                  onPressed: () => _clearSearch(state),
                  icon: const Icon(Icons.close_rounded, size: 18),
                  label: Text(hasActiveSearch ? '返回探索' : '取消'),
                ),
              if (!state.floatingNavigationBar)
                IconButton(
                  tooltip: '设置',
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const SettingsScreen()),
                  ),
                  icon: const Icon(Icons.settings_rounded),
                ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: SearchBar(
              controller: controller,
              focusNode: _searchFocusNode,
              onTap: () {
                if (!_searchActive) {
                  setState(() => _searchActive = true);
                }
              },
              hintText: '搜索歌曲、歌手、歌词或专辑…',
              backgroundColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.focused)
                    ? scheme.surfaceContainerHighest
                    : scheme.surfaceContainerHigh,
              ),
              elevation: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.focused) ? 3 : 0,
              ),
              shadowColor: WidgetStatePropertyAll(
                scheme.shadow.withValues(alpha: .22),
              ),
              padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 14),
              ),
              leading: Icon(Icons.search_rounded, color: scheme.primary),
              trailing: [
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: controller,
                  builder: (context, value, _) {
                    if (value.text.trim().isEmpty) {
                      return const SizedBox.shrink();
                    }
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: '清除搜索',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _clearSearch(state),
                          icon: const Icon(Icons.close_rounded, size: 20),
                        ),
                        IconButton.filledTonal(
                          tooltip: '立即搜索',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _executeSearch(state, value.text),
                          icon: const Icon(
                            Icons.arrow_forward_rounded,
                            size: 18,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
              onSubmitted: (val) => _executeSearch(state, val),
            ),
          ),
        ),
        if (state.searching)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 56),
              child: Center(child: MorphingLoadingIndicator()),
            ),
          )
        else if (allResults.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: _SearchFilterStrip(
              totalCount: allResults.length,
              artistMatchCount: artistMatched.length,
              albumMatchCount: albumMatched.length,
              filterMode: _filterMode,
              topArtists: topArtists,
              selectedArtistChip: _selectedArtistChip,
              onSelectMode: (mode) => setState(() {
                _filterMode = mode;
                _selectedArtistChip = null;
              }),
              onSelectArtistChip: (artist) => setState(() {
                if (_selectedArtistChip == artist) {
                  _selectedArtistChip = null;
                } else {
                  _selectedArtistChip = artist;
                }
              }),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: _SearchTopHitCard(
                query: activeQuery,
                topTrack: filteredResults.first,
                matchedTracks: filteredResults,
                isArtistCentric:
                    _selectedArtistChip != null ||
                    _filterMode == _SearchFilterMode.artist ||
                    (qLower.isNotEmpty &&
                        artistMatched.length >=
                            (allResults.length * 0.5).ceil()),
                artistDisplayName:
                    _selectedArtistChip ??
                    (artistMatched.isNotEmpty && activeQuery.isNotEmpty
                        ? activeQuery
                        : filteredResults.first.artist),
                state: state,
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SectionHeader(
              _selectedArtistChip != null
                  ? '「$_selectedArtistChip」相关曲目'
                  : '搜索结果',
              action: '播放全部 (${filteredResults.length})',
              onTap: () => _playAll(state, filteredResults),
            ),
          ),
          _EditorialTrackSliver(
            tracks: filteredResults,
            state: state,
            playlist: filteredResults,
          ),
        ] else if (activeQuery.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: _SearchEmptyStateCard(
              query: activeQuery,
              onClear: () => _clearSearch(state),
            ),
          ),
        ] else if (showSuggestions) ...[
          SliverToBoxAdapter(
            child: _SearchSuggestionsPopover(
              history: state.searchHistory,
              hotTags: tags,
              selectedTag: controller.text.trim(),
              onSelectQuery: (q) => _executeSearch(state, q),
              onDeleteHistory: state.removeSearchHistory,
              onClearHistory: state.clearSearchHistory,
            ),
          ),
        ] else ...[
          const SliverToBoxAdapter(child: SectionHeader('浏览分类')),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: width >= 960
                    ? 4
                    : width >= 620
                    ? 3
                    : 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 1.75,
              ),
              delegate: SliverChildBuilderDelegate((context, index) {
                final genre = _kSpotifyGenres[index];
                final coverUrl = index < coverPool.length
                    ? coverPool[index]
                    : null;
                return _SpotifyGenreCard(
                  genre: genre,
                  index: index,
                  coverUrl: coverUrl,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CategoryPlaylistsScreen(
                        category: genre.cat,
                        categoryName: genre.name,
                      ),
                    ),
                  ),
                );
              }, childCount: _kSpotifyGenres.length),
            ),
          ),
          if (state.topLists.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: SectionHeader(
                '官方巅峰榜',
                action: '全部 (${state.topLists.length})',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PlaylistCollectionScreen(
                      playlists: state.topLists,
                      title: '官方巅峰榜',
                    ),
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 204,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: state.topLists.length.clamp(0, 8),
                  separatorBuilder: (_, _) => const SizedBox(width: 14),
                  itemBuilder: (context, index) => _SpotifyPlaylistCard(
                    playlist: state.topLists[index],
                    subtitle: '官方排行榜',
                  ),
                ),
              ),
            ),
          ],
          if (newSongs.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: SectionHeader(
                '新声风向标 · 新歌速递',
                action: '播放全部',
                onTap: () => _playAll(state, newSongs),
              ),
            ),
            _EditorialTrackSliver(
              tracks: newSongs.take(10).toList(),
              state: state,
              playlist: newSongs,
            ),
          ],
        ],
        SliverToBoxAdapter(
          child: SizedBox(height: _shellBottomClearance(context, state)),
        ),
      ],
    );
  }
}

class _SearchSuggestionsPopover extends StatelessWidget {
  const _SearchSuggestionsPopover({
    required this.history,
    required this.hotTags,
    required this.selectedTag,
    required this.onSelectQuery,
    required this.onDeleteHistory,
    required this.onClearHistory,
  });

  final List<String> history;
  final List<String> hotTags;
  final String selectedTag;
  final ValueChanged<String> onSelectQuery;
  final ValueChanged<String> onDeleteHistory;
  final VoidCallback onClearHistory;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final state = MelodyScope.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 10 * (1 - t)),
          child: child,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (history.isNotEmpty) ...[
              Row(
                children: [
                  Text(
                    '最近搜索',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: state.emphasisWeight,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: scheme.onSurfaceVariant,
                    ),
                    onPressed: onClearHistory,
                    child: const Text('清空'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final item in history.take(10))
                    Material(
                      color: scheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(99),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(99),
                        onTap: () => onSelectQuery(item),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 7, 8, 7),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.history_rounded,
                                size: 14,
                                color: scheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 6),
                              ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 160,
                                ),
                                child: Text(
                                  item,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: scheme.onSurface,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => onDeleteHistory(item),
                                child: Padding(
                                  padding: const EdgeInsets.all(2),
                                  child: Icon(
                                    Icons.close_rounded,
                                    size: 14,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 20),
            ],
            if (hotTags.isNotEmpty) ...[
              Text(
                '大家都在搜',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: state.emphasisWeight,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 10,
                children: [
                  for (var i = 0; i < hotTags.length; i++)
                    Material(
                      color: selectedTag == hotTags[i]
                          ? scheme.primaryContainer
                          : scheme.surfaceContainerLow,
                      shape: RoundedSuperellipseBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: scheme.outlineVariant.withValues(alpha: .35),
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => onSelectQuery(hotTags[i]),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                i < 3
                                    ? Icons.trending_up_rounded
                                    : Icons.search_rounded,
                                size: 15,
                                color: i < 3
                                    ? scheme.primary
                                    : scheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                hotTags[i],
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: selectedTag == hotTags[i]
                                      ? state.emphasisWeight
                                      : FontWeight.w500,
                                  color: selectedTag == hotTags[i]
                                      ? scheme.onPrimaryContainer
                                      : scheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SearchFilterStrip extends StatelessWidget {
  const _SearchFilterStrip({
    required this.totalCount,
    required this.artistMatchCount,
    required this.albumMatchCount,
    required this.filterMode,
    required this.topArtists,
    required this.selectedArtistChip,
    required this.onSelectMode,
    required this.onSelectArtistChip,
  });

  final int totalCount;
  final int artistMatchCount;
  final int albumMatchCount;
  final _SearchFilterMode filterMode;
  final List<String> topArtists;
  final String? selectedArtistChip;
  final ValueChanged<_SearchFilterMode> onSelectMode;
  final ValueChanged<String> onSelectArtistChip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 38,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          ChoiceChip(
            label: Text('全部 ($totalCount)'),
            selected:
                filterMode == _SearchFilterMode.all &&
                selectedArtistChip == null,
            onSelected: (_) => onSelectMode(_SearchFilterMode.all),
            visualDensity: VisualDensity.compact,
          ),
          if (artistMatchCount > 0) ...[
            const SizedBox(width: 8),
            ChoiceChip(
              avatar: const Icon(Icons.person_search_rounded, size: 16),
              label: Text('歌手匹配 ($artistMatchCount)'),
              selected:
                  filterMode == _SearchFilterMode.artist &&
                  selectedArtistChip == null,
              onSelected: (_) => onSelectMode(_SearchFilterMode.artist),
              visualDensity: VisualDensity.compact,
            ),
          ],
          if (albumMatchCount > 0) ...[
            const SizedBox(width: 8),
            ChoiceChip(
              avatar: const Icon(Icons.album_rounded, size: 16),
              label: Text('专辑匹配 ($albumMatchCount)'),
              selected:
                  filterMode == _SearchFilterMode.album &&
                  selectedArtistChip == null,
              onSelected: (_) => onSelectMode(_SearchFilterMode.album),
              visualDensity: VisualDensity.compact,
            ),
          ],
          for (final artist in topArtists) ...[
            const SizedBox(width: 8),
            ActionChip(
              avatar: Icon(
                Icons.mic_external_on_rounded,
                size: 15,
                color: selectedArtistChip == artist
                    ? scheme.onPrimaryContainer
                    : scheme.primary,
              ),
              backgroundColor: selectedArtistChip == artist
                  ? scheme.primaryContainer
                  : scheme.surfaceContainerHigh,
              label: Text(
                artist,
                style: TextStyle(
                  color: selectedArtistChip == artist
                      ? scheme.onPrimaryContainer
                      : scheme.onSurface,
                ),
              ),
              onPressed: () => onSelectArtistChip(artist),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ],
      ),
    );
  }
}

class _SearchTopHitCard extends StatelessWidget {
  const _SearchTopHitCard({
    required this.query,
    required this.topTrack,
    required this.matchedTracks,
    required this.isArtistCentric,
    required this.artistDisplayName,
    required this.state,
  });

  final String query;
  final Track topTrack;
  final List<Track> matchedTracks;
  final bool isArtistCentric;
  final String artistDisplayName;
  final MelodyState state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: scheme.primary.withValues(alpha: .18)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => state.playTrack(topTrack, from: matchedTracks),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isArtistCentric
                              ? Icons.verified_rounded
                              : Icons.auto_awesome_rounded,
                          size: 13,
                          color: scheme.onPrimaryContainer,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          isArtistCentric ? '最佳匹配 · 歌手热曲' : '最佳匹配 · 单曲',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: state.emphasisWeight,
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '共 ${matchedTracks.length} 首曲目',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Cover(track: topTrack, size: 72, radius: 18),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isArtistCentric ? artistDisplayName : topTrack.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: state.emphasisWeight),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          isArtistCentric
                              ? '代表作《${topTrack.title}》· ${topTrack.album}'
                              : '${topTrack.artist} · ${topTrack.album}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _playAll(state, matchedTracks),
                      icon: const Icon(Icons.play_arrow_rounded, size: 20),
                      label: Text(isArtistCentric ? '播放歌手热曲' : '立即播放'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.tonalIcon(
                    onPressed: () {
                      for (final t
                          in matchedTracks.take(15).toList().reversed) {
                        state.enqueueNext(t);
                      }
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            '已将前 ${matchedTracks.take(15).length} 首加入下一首播放',
                          ),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                    icon: const Icon(Icons.queue_music_rounded, size: 19),
                    label: const Text('加入队列'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchEmptyStateCard extends StatelessWidget {
  const _SearchEmptyStateCard({required this.query, required this.onClear});

  final String query;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final state = MelodyScope.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 40, 24, 24),
      child: Column(
        children: [
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.search_off_rounded,
              size: 32,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            '未找到与「$query」相关的歌曲',
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: state.emphasisWeight),
          ),
          const SizedBox(height: 6),
          Text(
            '试试更换关键词、歌手名或检查拼写',
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 18),
          FilledButton.tonalIcon(
            onPressed: onClear,
            icon: const Icon(Icons.explore_rounded),
            label: const Text('返回探索页'),
          ),
        ],
      ),
    );
  }
}

/// Large M3 Expressive shortcut: tonal container, shaped glyph and a big
/// numeric readout as the visual anchor.
class _ExpressiveShortcut extends StatelessWidget {
  const _ExpressiveShortcut({
    required this.title,
    required this.count,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.shape,
    required this.onTap,
  });
  final String title;
  final int count;
  final IconData icon;
  final Color background;
  final Color foreground;
  final ShapeBorder shape;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MotionPress(
      child: Material(
        color: background,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(28),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 132,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: ShapeDecoration(
                          color: foreground.withValues(alpha: .14),
                          shape: shape,
                        ),
                        child: Icon(icon, color: foreground, size: 22),
                      ),
                      const Spacer(),
                      Icon(
                        Icons.arrow_outward_rounded,
                        size: 20,
                        color: foreground.withValues(alpha: .7),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    '$count',
                    style: text.headlineMedium?.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w800,
                      height: 1,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.labelLarge?.copyWith(
                      color: foreground.withValues(alpha: .85),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ignore: unused_element
class _PinnedLibraryTile extends StatelessWidget {
  const _PinnedLibraryTile({
    required this.title,
    required this.subtitle,
    required this.iconWidget,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final Widget iconWidget;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final state = MelodyScope.of(context);

    return MotionPress(
      child: Material(
        color: scheme.surfaceContainerLow,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: .22),
            width: 0.5,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                iconWidget,
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: state.emphasisWeight,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.push_pin_rounded, size: 16, color: scheme.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LibraryFilterChip extends StatelessWidget {
  const _LibraryFilterChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final state = MelodyScope.of(context);

    return Material(
      color: selected
          ? scheme.primaryContainer
          : scheme.surfaceContainerHigh.withValues(alpha: .7),
      borderRadius: BorderRadius.circular(99),
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: onSelected,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? state.emphasisWeight : FontWeight.normal,
              color: selected
                  ? scheme.onPrimaryContainer
                  : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _LibraryPlaylistTile extends StatelessWidget {
  const _LibraryPlaylistTile({required this.playlist});
  final MusicPlaylist playlist;

  @override
  Widget build(BuildContext context) {
    final state = MelodyScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isLocal = playlist.id.startsWith('local-');

    return MotionPress(
      child: Material(
        color: scheme.surfaceContainerLow,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: .18),
            width: 0.5,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => PlaylistScreen(playlist: playlist),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                Cover(
                  track: Track(
                    id: '',
                    title: playlist.name,
                    artist: '',
                    album: '',
                    coverUrl: playlist.coverUrl,
                    duration: Duration.zero,
                  ),
                  size: 52,
                  radius: 10,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        playlist.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: state.emphasisWeight,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${playlist.displayTrackCount} 首歌曲 · ${isLocal ? '本地自建' : '网易云收藏'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 13,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  int _filterIndex = 0;
  bool _isGridView = true;

  @override
  Widget build(BuildContext context) {
    final state = MelodyScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final width = MediaQuery.sizeOf(context).width;

    List<MusicPlaylist> filteredPlaylists;
    switch (_filterIndex) {
      case 1:
        filteredPlaylists = state.playlists;
        break;
      case 2:
        filteredPlaylists = state.cloudPlaylists;
        break;
      default:
        filteredPlaylists = state.allPlaylists;
    }

    return CustomScrollView(
      key: const PageStorageKey('library-scroll'),
      slivers: [
        SliverToBoxAdapter(
          child: PageTitle(
            '音乐库',
            actions: [
              IconButton(
                tooltip: '新建歌单',
                onPressed: () => _createPlaylist(context),
                icon: const Icon(Icons.add_rounded),
              ),
              IconButton(
                tooltip: state.loggedIn
                    ? '网易云账号 (${state.nickname})'
                    : '登录网易云音乐',
                onPressed: state.loggedIn
                    ? () => _accountSheet(context)
                    : () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const LoginScreen()),
                      ),
                icon: Icon(
                  state.loggedIn
                      ? Icons.cloud_done_rounded
                      : Icons.cloud_outlined,
                ),
              ),
              IconButton.filledTonal(
                tooltip: '设置',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const SettingsScreen()),
                ),
                icon: const Icon(Icons.settings_rounded),
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Material(
              color: scheme.surfaceContainerLow,
              shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(22),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                borderRadius: BorderRadius.circular(22),
                onTap: state.loggedIn
                    ? () => _accountSheet(context)
                    : () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const LoginScreen()),
                      ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      ArtworkAvatar(
                        url: state.avatarUrl,
                        diameter: 46,
                        fallback: const Icon(Icons.person_rounded, size: 26),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              state.loggedIn ? state.nickname : '连接网易云音乐',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(fontWeight: state.emphasisWeight),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              state.loggedIn
                                  ? '已同步云端歌单与红心曲库'
                                  : '登录以同步云端歌单与每日推荐',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                    fontSize: 11,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.arrow_forward_ios_rounded,
                        size: 13,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: _ExpressiveShortcut(
                    title: '我喜欢的音乐',
                    count: state.likedTrackIds.length,
                    icon: Icons.favorite_rounded,
                    background: scheme.primaryContainer,
                    foreground: scheme.onPrimaryContainer,
                    shape: const CircleBorder(),
                    onTap: () => _openLiked(context, state),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _ExpressiveShortcut(
                    title: '最近播放',
                    count: state.recent.length,
                    icon: Icons.history_rounded,
                    background: scheme.tertiaryContainer,
                    foreground: scheme.onTertiaryContainer,
                    shape: RoundedSuperellipseBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    onTap: () => _openTrackCollection(
                      context,
                      title: '最近播放',
                      tracks: state.recent,
                      emptyMessage: '还没有播放历史',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Material(
              color: scheme.secondaryContainer.withValues(alpha: .78),
              shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const ListeningStatsScreen(),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: scheme.onSecondaryContainer.withValues(
                            alpha: .14,
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.insights_rounded,
                          size: 19,
                          color: scheme.onSecondaryContainer,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '听歌足迹与周报统计',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: state.emphasisWeight,
                                color: scheme.onSecondaryContainer,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '本周已听 ${state.stats.weekLabel} · 连续 ${state.stats.streakDays} 天 · 累计 ${state.stats.totalPlays} 次',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: scheme.onSecondaryContainer.withValues(
                                  alpha: .78,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.arrow_forward_ios_rounded,
                        size: 13,
                        color: scheme.onSecondaryContainer.withValues(
                          alpha: .75,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _LibraryFilterChip(
                          label: '全部 (${state.allPlaylists.length})',
                          selected: _filterIndex == 0,
                          onSelected: () => setState(() => _filterIndex = 0),
                        ),
                        const SizedBox(width: 8),
                        _LibraryFilterChip(
                          label: '自建与本地 (${state.playlists.length})',
                          selected: _filterIndex == 1,
                          onSelected: () => setState(() => _filterIndex = 1),
                        ),
                        const SizedBox(width: 8),
                        _LibraryFilterChip(
                          label: '云端收藏 (${state.cloudPlaylists.length})',
                          selected: _filterIndex == 2,
                          onSelected: () => setState(() => _filterIndex = 2),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: _isGridView ? '切换为列表' : '切换为网格',
                  onPressed: () => setState(() => _isGridView = !_isGridView),
                  icon: Icon(
                    _isGridView
                        ? Icons.view_agenda_rounded
                        : Icons.grid_view_rounded,
                    size: 20,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (filteredPlaylists.isEmpty)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: Text('暂无匹配歌单')),
            ),
          )
        else if (_isGridView)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: width >= 960
                    ? 4
                    : width >= 620
                    ? 3
                    : 2,
                crossAxisSpacing: 14,
                mainAxisSpacing: 18,
                childAspectRatio: 0.78,
              ),
              delegate: SliverChildBuilderDelegate((context, index) {
                final playlist = filteredPlaylists[index];
                return _EditorialPlaylistCard(
                  playlist: playlist,
                  badgeText: playlist.id.startsWith('local-') ? '本地' : '云端',
                  subtitleText:
                      '${playlist.displayTrackCount} 首 · ${playlist.id.startsWith('local-') ? '本地' : '云端'}',
                );
              }, childCount: filteredPlaylists.length),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.separated(
              itemCount: filteredPlaylists.length,
              separatorBuilder: (_, _) => const SizedBox(height: 6),
              itemBuilder: (context, index) {
                final playlist = filteredPlaylists[index];
                return _LibraryPlaylistTile(playlist: playlist);
              },
            ),
          ),
        SliverToBoxAdapter(
          child: SizedBox(height: _shellBottomClearance(context, state)),
        ),
      ],
    );
  }
}

class MiniPlayer extends StatefulWidget {
  const MiniPlayer({super.key, required this.state, this.preview = false});
  final MelodyState state;
  final bool preview;

  @override
  State<MiniPlayer> createState() => _MiniPlayerState();
}

class MiniPlayerHero extends StatelessWidget {
  const MiniPlayerHero({super.key, required this.state});
  final MelodyState state;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: MiniPlayer(state: state),
  );
}

class _MiniPlayerState extends State<MiniPlayer> {
  final surfaceKey = GlobalKey();
  bool opening = false;
  double openingDrag = 0;
  _NowPlayingDrawerRoute? interactiveRoute;

  Rect get sourceRect {
    final box = surfaceKey.currentContext?.findRenderObject() as RenderBox?;
    final screen = MediaQuery.sizeOf(context);
    if (box == null || !box.hasSize) {
      return Rect.fromLTWH(12, screen.height - 160, screen.width - 24, 70);
    }
    final origin = box.localToGlobal(Offset.zero);
    return Rect.fromLTWH(origin.dx, origin.dy, box.size.width, box.size.height);
  }

  _NowPlayingDrawerRoute pushPlayer({required bool interactive}) {
    final route = _NowPlayingDrawerRoute(
      sourceRect: sourceRect,
      interactiveOpening: interactive,
    );
    opening = true;
    Navigator.push(context, route).whenComplete(() {
      if (mounted) {
        opening = false;
        interactiveRoute = null;
      }
    });
    return route;
  }

  void openPlayer() {
    if (opening) return;
    pushPlayer(interactive: false);
  }

  void updateOpening(DragUpdateDetails details) {
    if (opening) return;
    // Pushing during a drag cancels the source route's active pointers.
    // Recognise the swipe first, then start the normal opening transition.
    openingDrag = math.max(0, openingDrag - details.delta.dy);
  }

  void endOpening(DragEndDetails details) {
    final shouldOpen =
        openingDrag >= 20 || (details.primaryVelocity ?? 0) < -260;
    openingDrag = 0;
    if (shouldOpen) openPlayer();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final scheme = Theme.of(context).colorScheme;
    final gradient = _miniGradient(state, scheme);
    final foreground = _miniForeground(gradient);
    return Padding(
      padding: widget.preview
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 12),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragStart: (_) => openingDrag = 0,
        onVerticalDragCancel: () => openingDrag = 0,
        onVerticalDragUpdate: updateOpening,
        onVerticalDragEnd: endOpening,
        child: SizedBox(
          key: surfaceKey,
          child: _GlassSurface(
            enabled: false,
            borderRadius: BorderRadius.circular(24),
            child: Material(
              color: gradient.last,
              elevation: 1,
              shadowColor: scheme.shadow.withValues(alpha: .16),
              borderRadius: BorderRadius.circular(24),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: openPlayer,
                child: SizedBox(
                  height: 70,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: _MiniGradientFill(colors: gradient),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 9),
                        child: Row(
                          children: [
                            const SizedBox(width: 8),
                            Expanded(
                              child: _MiniSwipeSkip(
                                onSkip: state.skip,
                                child: Row(
                                  children: [
                                    _PlayerElementHero(
                                      tag: 'now-cover',
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: Cover(
                                        track: state.current,
                                        size: 54,
                                        radius: 0,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          _PlayerElementHero(
                                            tag: 'now-title',
                                            child: Text(
                                              state.current.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: foreground,
                                                fontWeight: MelodyScope.of(
                                                  context,
                                                ).emphasisWeight,
                                              ),
                                            ),
                                          ),
                                          _PlayerElementHero(
                                            tag: 'now-artist',
                                            child: Text(
                                              state.current.artist,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall
                                                  ?.copyWith(
                                                    color: foreground
                                                        .withValues(alpha: .74),
                                                  ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            _PlayerElementHero(
                              tag: 'now-play',
                              child: ExpressiveIconButton(
                                tooltip: state.playing ? '暂停' : '播放',
                                onPressed: state.togglePlay,
                                selected: state.playing,
                                backgroundColor: foreground,
                                foregroundColor: gradient.first,
                                icon: Icon(
                                  state.playing
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: '下一首',
                              onPressed: () => state.skip(1),
                              color: foreground,
                              icon: const Icon(Icons.skip_next_rounded),
                            ),
                            _QueueButton(color: foreground),
                            const SizedBox(width: 4),
                          ],
                        ),
                      ),
                      Positioned(
                        left: 14,
                        right: 14,
                        bottom: 3,
                        child: state.preparingPlayback
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(99),
                                child: LinearProgressIndicator(
                                  minHeight: 4,
                                  color: foreground,
                                  backgroundColor: foreground.withValues(
                                    alpha: .18,
                                  ),
                                  semanticsLabel: '正在准备播放',
                                  // Flutter exposes the current Material
                                  // appearance through this compatibility flag.
                                  // ignore: deprecated_member_use
                                  year2023: false,
                                ),
                              )
                            : _PlaybackTimelineBuilder(
                                state: state,
                                builder: (context, timeline) =>
                                    _MiniPlaybackProgress(
                                      color: foreground,
                                      value:
                                          timeline.duration.inMilliseconds <= 0
                                          ? 0
                                          : (timeline.position.inMilliseconds /
                                                    timeline
                                                        .duration
                                                        .inMilliseconds)
                                                .clamp(0, 1),
                                    ),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Route<void> _lyricsRoute() =>
    MaterialPageRoute<void>(builder: (context) => const LyricsScreen());

class _NowPlayingDrawerRoute extends PageRoute<void> {
  _NowPlayingDrawerRoute({
    required this.sourceRect,
    required this.interactiveOpening,
    this.sourceRadius = 24,
    this.floatingSource = false,
  }) : directGestureProgress = interactiveOpening;

  final Rect sourceRect;
  final double sourceRadius;
  final bool floatingSource;
  final bool interactiveOpening;
  AnimationController? drawerController;
  bool removing = false;
  bool directGestureProgress;
  bool heroGestureActive = false;

  static const double _snapThreshold = .5;
  static const double _flingThreshold = 650;
  double get dragDistance => sourceRect.top.clamp(240, 900);

  @override
  bool get opaque => true;

  @override
  bool get barrierDismissible => false;

  @override
  Color? get barrierColor => Colors.transparent;

  @override
  String? get barrierLabel => '关闭播放器';

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 280);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 240);

  @override
  AnimationController createAnimationController() {
    drawerController = super.createAnimationController();
    return drawerController!;
  }

  @override
  TickerFuture didPush() {
    final transition = super.didPush();
    if (!interactiveOpening) return transition;
    // Navigator installs the route controller during push. Freeze it here,
    // before the first frame, so the opening progress belongs to the finger
    // rather than to the route's automatic forward animation.
    drawerController!
      ..stop()
      ..value = 0;
    return TickerFuture.complete();
  }

  void updateInteractiveOpening(DragUpdateDetails details) {
    final controller = drawerController;
    if (controller == null || removing) return;
    controller.stop();
    controller.value = (controller.value - details.delta.dy / dragDistance)
        .clamp(0, 1);
  }

  Future<void> endInteractiveOpening(DragEndDetails details) async {
    final controller = drawerController;
    if (controller == null || removing) return;
    await _settleAfterDrag(details);
  }

  void updateInteractiveClosing(DragUpdateDetails details) {
    final controller = drawerController;
    if (controller == null || removing) return;
    if (!heroGestureActive) {
      heroGestureActive = true;
      navigator?.didStartUserGesture();
    }
    directGestureProgress = true;
    controller.stop();
    controller.value = (controller.value - details.delta.dy / dragDistance)
        .clamp(0, 1);
  }

  Future<void> endInteractiveClosing(DragEndDetails details) async {
    final controller = drawerController;
    if (controller == null || removing) return;
    await _settleAfterDrag(details);
  }

  Future<void> _settleAfterDrag(DragEndDetails details) async {
    final controller = drawerController;
    if (controller == null || removing) return;
    final velocity = details.primaryVelocity ?? 0;
    final hasFling = velocity.abs() >= _flingThreshold;
    final shouldOpen = hasFling
        ? velocity < 0
        : controller.value >= _snapThreshold;
    final normalizedVelocity = (-velocity / dragDistance).clamp(-4.0, 4.0);
    final settleVelocity = shouldOpen
        ? math.max(1.15, normalizedVelocity)
        : math.min(-1.15, normalizedVelocity);

    // Keep progress linear while the critically damped spring completes the
    // remaining distance. This preserves continuity with the user's finger.
    directGestureProgress = true;
    removing = !shouldOpen;
    try {
      await controller
          .fling(
            velocity: settleVelocity,
            springDescription: SpringDescription.withDampingRatio(
              mass: 1,
              stiffness: 460,
              ratio: 1.01,
            ),
          )
          .orCancel;
    } on TickerCanceled {
      return;
    }
    if (shouldOpen) {
      directGestureProgress = false;
      changedInternalState();
    }
    if (heroGestureActive) {
      heroGestureActive = false;
      navigator?.didStopUserGesture();
    }
    if (!shouldOpen) navigator?.pop();
  }

  void cancelInteractiveClosing() {
    if (heroGestureActive && !removing) {
      unawaited(_settleAfterDrag(DragEndDetails(primaryVelocity: 0)));
    }
  }

  @override
  void dispose() {
    if (heroGestureActive) navigator?.didStopUserGesture();
    super.dispose();
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => _SwipeDownDismiss(route: this, child: const _NowPlayingHost());

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final state = MelodyScope.of(context);
    final miniColors = _miniGradient(state, scheme);
    final targetColors = state.gradientPlayerBackground
        ? miniColors
        : [scheme.surfaceContainer, scheme.surfaceContainer];

    if (MediaQuery.disableAnimationsOf(context)) {
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: state.gradientPlayerBackground
              ? LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: targetColors,
                )
              : null,
          color: state.gradientPlayerBackground
              ? null
              : scheme.surfaceContainer,
        ),
        child: child,
      );
    }
    if (animation.status == AnimationStatus.completed &&
        !directGestureProgress) {
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: state.gradientPlayerBackground
              ? LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: targetColors,
                )
              : null,
          color: state.gradientPlayerBackground
              ? null
              : scheme.surfaceContainer,
        ),
        child: child,
      );
    }
    return AnimatedBuilder(
      animation: animation,
      child: RepaintBoundary(child: child),
      builder: (context, child) {
        final value = directGestureProgress
            ? animation.value
            : animation.status == AnimationStatus.reverse
            ? Curves.fastOutSlowIn.flipped.transform(animation.value)
            : Curves.fastOutSlowIn.transform(animation.value);
        final screen = MediaQuery.sizeOf(context);
        final bounds = Rect.lerp(sourceRect, Offset.zero & screen, value)!;
        final radius = sourceRadius * (1 - value);
        final contentOpacity = const Interval(
          .30,
          .72,
          curve: Curves.easeOutCubic,
        ).transform(value);
        final bgColors = [
          Color.lerp(miniColors.first, targetColors.first, value)!,
          Color.lerp(miniColors.last, targetColors.last, value)!,
        ];
        return Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: .16 * value),
                ),
              ),
            ),
            Positioned.fromRect(
              rect: bounds,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: bgColors,
                    ),
                  ),
                  child: Stack(
                    children: [
                      OverflowBox(
                        alignment: Alignment.topCenter,
                        minWidth: screen.width,
                        maxWidth: screen.width,
                        minHeight: screen.height,
                        maxHeight: screen.height,
                        child: TickerMode(
                          enabled: value >= .999,
                          child: Opacity(opacity: contentOpacity, child: child),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SwipeDownDismiss extends StatelessWidget {
  const _SwipeDownDismiss({required this.route, required this.child});

  final _NowPlayingDrawerRoute route;
  final Widget child;

  @override
  Widget build(BuildContext context) => _NowPlayingDismissScope(
    onUpdate: route.updateInteractiveClosing,
    onEnd: route.endInteractiveClosing,
    onCancel: route.cancelInteractiveClosing,
    child: Stack(
      children: [
        Positioned.fill(child: child),
        Positioned(
          top: 0,
          left: 84,
          right: 84,
          height: MediaQuery.paddingOf(context).top + 70,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onVerticalDragUpdate: route.updateInteractiveClosing,
            onVerticalDragEnd: route.endInteractiveClosing,
            onVerticalDragCancel: route.cancelInteractiveClosing,
          ),
        ),
      ],
    ),
  );
}

class _NowPlayingDismissScope extends InheritedWidget {
  const _NowPlayingDismissScope({
    required this.onUpdate,
    required this.onEnd,
    required this.onCancel,
    required super.child,
  });

  final GestureDragUpdateCallback onUpdate;
  final GestureDragEndCallback onEnd;
  final VoidCallback onCancel;

  static _NowPlayingDismissScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_NowPlayingDismissScope>() ??
      _NowPlayingDismissScope(
        onUpdate: (_) {},
        onEnd: (_) {},
        onCancel: () {},
        child: const SizedBox.shrink(),
      );

  @override
  bool updateShouldNotify(_NowPlayingDismissScope oldWidget) => false;
}

class _NowPlayingHost extends StatelessWidget {
  const _NowPlayingHost();

  @override
  Widget build(BuildContext context) {
    final state = MelodyScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: state.gradientPlayerBackground
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: _miniGradient(state, scheme),
              )
            : null,
        color: state.gradientPlayerBackground ? null : scheme.surfaceContainer,
      ),
      child: Navigator(
        onGenerateRoute: (settings) => PageRouteBuilder<void>(
          settings: settings,
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (context, animation, secondaryAnimation) =>
              const PlayerScreen(),
        ),
      ),
    );
  }
}

class PlayerScreen extends StatelessWidget {
  const PlayerScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return _buildPlayer(context);
  }

  Widget _buildPlayer(BuildContext context) {
    final state = MelodyScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final coverShape =
        M3ContentShape.values[state.cardShape('player_cover', 4)];
    final coverBorder = _m3ContentBorder(coverShape);
    final dismiss = _NowPlayingDismissScope.of(context);
    final viewport = MediaQuery.sizeOf(context);
    final isWideOrLandscape =
        viewport.width >= 840 ||
        (viewport.width >= 580 && viewport.width > viewport.height * 1.15);
    if (isWideOrLandscape) {
      return _TabletPlayerScreen(dismiss: dismiss);
    }
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragUpdate: dismiss.onUpdate,
      onVerticalDragEnd: dismiss.onEnd,
      onVerticalDragCancel: dismiss.onCancel,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          scrolledUnderElevation: 0,
          systemOverlayStyle: Theme.of(context).brightness == Brightness.dark
              ? SystemUiOverlayStyle.light
              : SystemUiOverlayStyle.dark,
          leading: IconButton(
            tooltip: '收起播放器',
            onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
          ),
          title: Column(
            children: [
              Text('正在播放', style: Theme.of(context).textTheme.labelMedium),
              Text(
                state.current.album,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ],
          ),
          centerTitle: true,
          actions: [
            IconButton(
              onPressed: () => _trackActions(context, state.current),
              icon: const Icon(Icons.more_vert_rounded),
            ),
          ],
        ),
        body: Stack(
          children: [
            if (state.gradientPlayerBackground) ...[
              Positioned.fill(
                child: _MiniGradientFill(colors: _miniGradient(state, scheme)),
              ),
              Positioned.fill(
                child: AlbumBackground(
                  singleColor: state.singleColorPlayerBackground,
                  colors: state.flowPalette,
                  trackId: state.current.id,
                  coverUrl: state.current.coverUrl,
                  lowPower: state.efficientRendering,
                  animate: state.playing,
                ),
              ),
            ],
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 10, 24, 16),
                child: Column(
                  children: [
                    Expanded(
                      child: Center(
                        child: GestureDetector(
                          onTap: () => Navigator.push(context, _lyricsRoute()),
                          onLongPress: () => _editCardShape(
                            context,
                            state,
                            'player_cover',
                            title: '播放页封面形状',
                          ),
                          child: AspectRatio(
                            aspectRatio: 1,
                            child: _MiniSwipeSkip(
                              onSkip: state.skip,
                              clipWhenSliding: false,
                              child: _PlayerElementHero(
                                tag: 'now-cover',
                                shape: coverBorder,
                                child: Cover(
                                  track: state.current,
                                  size: 500,
                                  radius: 0,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _PlayerElementHero(
                                tag: 'now-title',
                                child: Text(
                                  state.current.title,
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall
                                      ?.copyWith(
                                        fontWeight: MelodyScope.of(
                                          context,
                                        ).emphasisWeight,
                                      ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () => _triggerArtistSearchFromPlayer(
                                    context,
                                    state,
                                    state.current.artist,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 2,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(
                                          child: _PlayerElementHero(
                                            tag: 'now-artist',
                                            child: Text(
                                              state.current.artist,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleMedium
                                                  ?.copyWith(
                                                    color:
                                                        scheme.onSurfaceVariant,
                                                  ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 2),
                                        Icon(
                                          Icons.chevron_right_rounded,
                                          size: 18,
                                          color: scheme.onSurfaceVariant
                                              .withValues(alpha: .72),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        ExpressiveIconButton(
                          onPressed: () => state.toggleLike(state.current),
                          selected: state.isLiked(state.current),
                          tonal: true,
                          icon: Icon(
                            state.isLiked(state.current)
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                          ),
                        ),
                      ],
                    ),
                    if (state.message != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          state.message!,
                          style: TextStyle(color: scheme.error),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    const SizedBox(height: 12),
                    _PlaybackTimelineBuilder(
                      state: state,
                      builder: (context, timeline) => Column(
                        children: [
                          M3EWavyProgressIndicator(
                            indeterminate: state.preparingPlayback,
                            value: timeline.duration.inMilliseconds == 0
                                ? 0
                                : (timeline.position.inMilliseconds /
                                          timeline.duration.inMilliseconds)
                                      .clamp(0, 1),
                            onChanged: state.preparingPlayback
                                ? null
                                : (v) => state.seek(
                                    Duration(
                                      milliseconds:
                                          (timeline.duration.inMilliseconds * v)
                                              .round(),
                                    ),
                                  ),
                            animate: state.playing || state.preparingPlayback,
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(_duration(timeline.position)),
                              Text(
                                '-${_duration(timeline.duration - timeline.position)}',
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    _PlayerTransportControls(state: state),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _PlayerAction(
                          icon: Icons.lyrics_rounded,
                          label: '歌词',
                          onTap: () => Navigator.push(context, _lyricsRoute()),
                        ),
                        _PlayerAction(
                          icon: Icons.high_quality_rounded,
                          label: state.quality.label,
                          onTap: () => _qualitySheet(context),
                        ),
                        _PlayerAction(
                          icon: Icons.queue_music_rounded,
                          label: '队列',
                          onTap: () => _showQueue(context),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabletPlayerScreen extends StatelessWidget {
  const _TabletPlayerScreen({this.dismiss});

  final _NowPlayingDismissScope? dismiss;

  @override
  Widget build(BuildContext context) {
    final state = MelodyScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final lyricInk = _albumLyricInk(state.coverPalette, isDark);
    final contrastBase = isDark ? Colors.black : Colors.white;
    final shape = M3ContentShape.values[state.cardShape('player_cover', 4)];
    final coverBorder = _m3ContentBorder(shape);
    final dismissScope = dismiss ?? _NowPlayingDismissScope.of(context);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragUpdate: dismissScope.onUpdate,
      onVerticalDragEnd: dismissScope.onEnd,
      onVerticalDragCancel: dismissScope.onCancel,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            if (state.gradientPlayerBackground) ...[
              Positioned.fill(
                child: _MiniGradientFill(colors: _miniGradient(state, scheme)),
              ),
              Positioned.fill(
                child: RepaintBoundary(
                  child: AlbumBackground(
                    singleColor: state.singleColorPlayerBackground,
                    colors: state.flowPalette,
                    trackId: state.current.id,
                    coverUrl: state.current.coverUrl,
                    lowPower: state.efficientRendering,
                    animate: state.playing,
                  ),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(
                    color: contrastBase.withValues(
                      alpha: isDark
                          ? (state.singleColorPlayerBackground ? .22 : .08)
                          : 0,
                    ),
                  ),
                ),
              ),
            ],
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compactHeight = constraints.maxHeight < 520;
                  final hPad = compactHeight ? 20.0 : 36.0;
                  final vPad = compactHeight ? 8.0 : 20.0;
                  return Row(
                    children: [
                      // Left: Material 3 Expressive Music Deck
                      Expanded(
                        flex: 9,
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            hPad,
                            vPad,
                            compactHeight ? 16 : 28,
                            compactHeight ? 10 : 24,
                          ),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 480),
                              child: Column(
                                children: [
                                  // Top utility bar
                                  Row(
                                    children: [
                                      IconButton.filledTonal(
                                        visualDensity: compactHeight
                                            ? VisualDensity.compact
                                            : VisualDensity.standard,
                                        tooltip: '收起播放器',
                                        onPressed: () => Navigator.of(
                                          context,
                                          rootNavigator: true,
                                        ).pop(),
                                        icon: const Icon(
                                          Icons.keyboard_arrow_down_rounded,
                                        ),
                                      ),
                                      const Spacer(),
                                      ActionChip(
                                        visualDensity: VisualDensity.compact,
                                        avatar: const Icon(
                                          Icons.high_quality_rounded,
                                          size: 15,
                                        ),
                                        label: Text(
                                          state.quality.label,
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                        onPressed: () => _qualitySheet(context),
                                      ),
                                      const SizedBox(width: 4),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        tooltip: '歌词与背景设置',
                                        color: lyricInk,
                                        onPressed: () =>
                                            _lyricPickerSheet(context),
                                        icon: const Icon(Icons.tune_rounded),
                                      ),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        tooltip: '播放队列',
                                        color: lyricInk,
                                        onPressed: () => _showQueue(context),
                                        icon: const Icon(
                                          Icons.queue_music_rounded,
                                        ),
                                      ),
                                      IconButton(
                                        visualDensity: compactHeight
                                            ? VisualDensity.compact
                                            : VisualDensity.standard,
                                        color: lyricInk,
                                        tooltip: '更多操作',
                                        onPressed: () => _trackActions(
                                          context,
                                          state.current,
                                        ),
                                        icon: const Icon(
                                          Icons.more_vert_rounded,
                                        ),
                                      ),
                                    ],
                                  ),
                                  SizedBox(height: compactHeight ? 6 : 14),

                                  // Expressive Hero Cover
                                  Expanded(
                                    child: Center(
                                      child: ConstrainedBox(
                                        constraints: BoxConstraints(
                                          maxWidth: compactHeight ? 240 : 380,
                                          maxHeight: compactHeight ? 240 : 380,
                                        ),
                                        child: AspectRatio(
                                          aspectRatio: 1,
                                          child: GestureDetector(
                                            onLongPress: () => _editCardShape(
                                              context,
                                              state,
                                              'player_cover',
                                              title: '播放页封面形状',
                                            ),
                                            child: _MiniSwipeSkip(
                                              onSkip: state.skip,
                                              clipWhenSliding: false,
                                              child: AnimatedScale(
                                                scale: state.playing ? 1.0 : 0.94,
                                                duration: const Duration(
                                                  milliseconds: 380,
                                                ),
                                                curve: Curves.easeOutBack,
                                                child: Container(
                                                  decoration: BoxDecoration(
                                                    boxShadow: [
                                                      BoxShadow(
                                                        color: Colors.black
                                                            .withValues(
                                                              alpha: isDark
                                                                  ? 0.35
                                                                  : 0.16,
                                                            ),
                                                        blurRadius: 28,
                                                        spreadRadius: 2,
                                                        offset: const Offset(
                                                          0,
                                                          12,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                  child: _PlayerElementHero(
                                                    tag: 'now-cover',
                                                    shape: coverBorder,
                                                    child: Cover(
                                                      track: state.current,
                                                      size: 600,
                                                      radius: 0,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  SizedBox(height: compactHeight ? 8 : 16),

                                  // Track Title, Artist & Like
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            _PlayerElementHero(
                                              tag: 'now-title',
                                              child: Text(
                                                state.current.title,
                                                maxLines: compactHeight ? 1 : 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: (compactHeight
                                                        ? Theme.of(context)
                                                              .textTheme
                                                              .titleLarge
                                                        : Theme.of(context)
                                                              .textTheme
                                                              .headlineSmall)
                                                    ?.copyWith(
                                                      fontWeight:
                                                          state.emphasisWeight,
                                                      color: lyricInk,
                                                    ),
                                              ),
                                            ),
                                            Material(
                                              color: Colors.transparent,
                                              child: InkWell(
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                                onTap: () =>
                                                    _triggerArtistSearchFromPlayer(
                                                      context,
                                                      state,
                                                      state.current.artist,
                                                    ),
                                                child: Padding(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        vertical: 2,
                                                      ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Flexible(
                                                        child: _PlayerElementHero(
                                                          tag: 'now-artist',
                                                          child: Text(
                                                            state
                                                                .current
                                                                .artist,
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: Theme.of(
                                                              context,
                                                            )
                                                                .textTheme
                                                                .titleMedium
                                                                ?.copyWith(
                                                                  color: lyricInk
                                                                      .withValues(
                                                                        alpha:
                                                                            .74,
                                                                      ),
                                                                ),
                                                          ),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 2),
                                                      Icon(
                                                        Icons
                                                            .chevron_right_rounded,
                                                        size: 18,
                                                        color: lyricInk
                                                            .withValues(
                                                              alpha: .68,
                                                            ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      ExpressiveIconButton(
                                        onPressed: () =>
                                            state.toggleLike(state.current),
                                        selected: state.isLiked(state.current),
                                        tonal: true,
                                        icon: Icon(
                                          state.isLiked(state.current)
                                              ? Icons.favorite_rounded
                                              : Icons.favorite_border_rounded,
                                        ),
                                      ),
                                    ],
                                  ),
                                  SizedBox(height: compactHeight ? 4 : 10),

                                  // Timeline Progress
                                  _PlaybackTimelineBuilder(
                                    state: state,
                                    builder: (context, timeline) => Column(
                                      children: [
                                        M3EWavyProgressIndicator(
                                          indeterminate:
                                              state.preparingPlayback,
                                          value:
                                              timeline
                                                      .duration
                                                      .inMilliseconds ==
                                                  0
                                              ? 0
                                              : (timeline
                                                            .position
                                                            .inMilliseconds /
                                                        timeline
                                                            .duration
                                                            .inMilliseconds)
                                                    .clamp(0, 1),
                                          onChanged: state.preparingPlayback
                                              ? null
                                              : (value) => state.seek(
                                                  Duration(
                                                    milliseconds:
                                                        (timeline
                                                                    .duration
                                                                    .inMilliseconds *
                                                                value)
                                                            .round(),
                                                  ),
                                                ),
                                          animate:
                                              state.playing ||
                                              state.preparingPlayback,
                                        ),
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text(
                                              _duration(timeline.position),
                                              style: TextStyle(
                                                color: lyricInk.withValues(
                                                  alpha: .72,
                                                ),
                                              ),
                                            ),
                                            Text(
                                              '-${_duration(timeline.duration - timeline.position)}',
                                              style: TextStyle(
                                                color: lyricInk.withValues(
                                                  alpha: .72,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  SizedBox(height: compactHeight ? 4 : 8),

                                  // Expressive Transport Controls
                                  _PlayerTransportControls(state: state),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),

                      // Right: Expressive Lyric Stage
                      const Expanded(
                        flex: 11,
                        child: LyricsScreen(embedded: true),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LyricLineMotion {
  const _LyricLineMotion({
    required this.serial,
    required this.offset,
    required this.activeIndex,
    required this.mass,
    required this.stiffness,
    required this.damping,
    this.cancel = false,
  });

  const _LyricLineMotion.idle()
    : serial = 0,
      offset = 0,
      activeIndex = -1,
      mass = 1,
      stiffness = 210,
      damping = 25,
      cancel = false;

  final int serial;
  final double offset;
  final int activeIndex;
  final double mass;
  final double stiffness;
  final double damping;
  final bool cancel;
}

class _LyricLineSpringShift extends StatefulWidget {
  const _LyricLineSpringShift({
    required this.motion,
    required this.index,
    required this.child,
    this.scrollListenable,
    this.edgeBlurEnabled = false,
    this.topClearStart = 0,
    this.topFadeSpan = 1,
    this.bottomClearEnd = double.infinity,
    this.bottomFadeSpan = 1,
  });

  final ValueListenable<_LyricLineMotion> motion;
  final int index;
  final Widget child;
  final Listenable? scrollListenable;
  final bool edgeBlurEnabled;
  final double topClearStart;
  final double topFadeSpan;
  final double bottomClearEnd;
  final double bottomFadeSpan;

  @override
  State<_LyricLineSpringShift> createState() => _LyricLineSpringShiftState();
}

class _LyricLineSpringShiftState extends State<_LyricLineSpringShift>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller = AnimationController.unbounded(
    vsync: this,
  );
  Timer? delayTimer;
  int lastSerial = 0;

  @override
  void initState() {
    super.initState();
    widget.motion.addListener(_handleMotion);
  }

  @override
  void didUpdateWidget(covariant _LyricLineSpringShift oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.motion == widget.motion) return;
    oldWidget.motion.removeListener(_handleMotion);
    widget.motion.addListener(_handleMotion);
  }

  void _handleMotion() {
    final motion = widget.motion.value;
    if (motion.serial <= lastSerial) return;
    lastSerial = motion.serial;
    delayTimer?.cancel();
    if (motion.cancel) {
      controller
        ..stop()
        ..value = 0;
      return;
    }
    final previousVelocity = controller.isAnimating ? controller.velocity : 0.0;
    final start = controller.value + motion.offset;
    controller
      ..stop()
      ..value = start;
    if (start.abs() < .25) {
      controller.value = 0;
      return;
    }
    final distance = (widget.index - motion.activeIndex).abs().clamp(0, 8);
    final delayMs = (distance * 9).clamp(0, 64);
    void startSpring() {
      if (!mounted || lastSerial != motion.serial) return;
      controller.animateWith(
        SpringSimulation(
          SpringDescription(
            mass: motion.mass,
            stiffness: motion.stiffness,
            damping: motion.damping,
          ),
          controller.value,
          0,
          previousVelocity,
        ),
      );
    }

    if (delayMs <= 0) {
      startSpring();
    } else {
      delayTimer = Timer(Duration(milliseconds: delayMs), startSpring);
    }
  }

  @override
  void dispose() {
    delayTimer?.cancel();
    widget.motion.removeListener(_handleMotion);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _LyricSpringAndBlurBox(
    springOffset: controller,
    scrollListenable: widget.scrollListenable,
    edgeBlurEnabled: widget.edgeBlurEnabled,
    topClearStart: widget.topClearStart,
    topFadeSpan: widget.topFadeSpan,
    bottomClearEnd: widget.bottomClearEnd,
    bottomFadeSpan: widget.bottomFadeSpan,
    child: RepaintBoundary(child: widget.child),
  );
}

class _PlayerTransportControls extends StatefulWidget {
  const _PlayerTransportControls({required this.state});
  final MelodyState state;

  @override
  State<_PlayerTransportControls> createState() =>
      _PlayerTransportControlsState();
}

class _PlayerTransportControlsState extends State<_PlayerTransportControls> {
  int pressed = -1;

  Widget item(int index, Widget child) => AnimatedScale(
    duration: const Duration(milliseconds: 220),
    curve: Curves.easeOutBack,
    scale: pressed < 0
        ? 1
        : pressed == index
        ? .90
        : (pressed - index).abs() == 1
        ? .96
        : .985,
    child: Listener(
      onPointerDown: (_) => setState(() => pressed = index),
      onPointerUp: (_) => setState(() => pressed = -1),
      onPointerCancel: (_) => setState(() => pressed = -1),
      child: child,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final repeatOne = state.repeatMode == PlaybackRepeatMode.one;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        item(
          0,
          ExpressiveIconButton(
            tooltip: state.shuffleEnabled ? '随机播放已开启' : '开启随机播放',
            onPressed: state.toggleShuffle,
            selected: state.shuffleEnabled,
            tonal: true,
            icon: const Icon(Icons.shuffle_rounded),
          ),
        ),
        item(
          1,
          IconButton(
            iconSize: 42,
            onPressed: () => state.skip(-1),
            icon: const Icon(Icons.skip_previous_rounded),
          ),
        ),
        item(
          2,
          _PlayerElementHero(
            tag: 'now-play',
            child: ExpressiveIconButton(
              size: 82,
              iconSize: 46,
              onPressed: state.togglePlay,
              selected: state.playing,
              icon: Icon(
                state.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              ),
            ),
          ),
        ),
        item(
          3,
          IconButton(
            iconSize: 42,
            onPressed: () => state.skip(1),
            icon: const Icon(Icons.skip_next_rounded),
          ),
        ),
        item(
          4,
          ExpressiveIconButton(
            tooltip: repeatOne ? '单曲循环' : '列表循环',
            onPressed: state.cycleRepeatMode,
            selected: repeatOne,
            tonal: true,
            icon: Icon(
              repeatOne ? Icons.repeat_one_rounded : Icons.repeat_rounded,
            ),
          ),
        ),
      ],
    );
  }
}

class LyricsScreen extends StatefulWidget {
  const LyricsScreen({super.key, this.embedded = false});
  final bool embedded;
  @override
  State<LyricsScreen> createState() => _LyricsScreenState();
}

class _LyricsScreenState extends State<LyricsScreen>
    with WidgetsBindingObserver {
  static const estimatedLyricExtent = 116.0;
  final controller = ScrollController();
  final Map<String, GlobalKey> lyricItemKeys = {};
  Timer? _lyricClockTimer;
  int _activeLyricFps = 0;
  bool _tickerModeEnabled = true;
  bool _appActive = true;
  final ValueNotifier<_LyricLineMotion> lineMotion = ValueNotifier(
    const _LyricLineMotion.idle(),
  );
  late final ValueNotifier<Duration> lyricClock;
  MelodyState? melodyState;
  int liveActive = -1;
  int liveActiveMask = 0;
  String liveTrackId = '';
  String keyedTrackId = '';
  int lastIndex = -1;
  int scrollRequest = 0;
  int motionSerial = 0;
  bool userScrolling = false;
  double userDragOffset = 0;
  bool showLocateButton = false;
  bool dockVisible = true;
  bool dockKeepBlur = true;
  Timer? resumeTimer;
  Timer? dockIdleTimer;
  Timer? dockBlurTimer;

  void _scheduleDockHide() {
    if (widget.embedded) return;
    dockIdleTimer?.cancel();
    final delay = melodyState?.lyricDockHideDelaySeconds ?? 5;
    if (delay <= 0) {
      if (!dockVisible || !dockKeepBlur) {
        setState(() {
          dockVisible = true;
          dockKeepBlur = true;
        });
      }
      return;
    }
    dockIdleTimer = Timer(Duration(seconds: delay), () {
      if (!mounted || userScrolling || !dockVisible) return;
      setState(() => dockVisible = false);
      dockBlurTimer?.cancel();
      dockBlurTimer = Timer(const Duration(milliseconds: 440), () {
        if (mounted && !dockVisible) {
          setState(() => dockKeepBlur = false);
        }
      });
    });
  }

  void _wakeDock() {
    if (widget.embedded) return;
    dockBlurTimer?.cancel();
    if (!dockVisible || !dockKeepBlur) {
      setState(() {
        dockVisible = true;
        dockKeepBlur = true;
      });
    }
    _scheduleDockHide();
  }

  bool _hasDisplayableLyrics(MelodyState state) =>
      !state.loadingLyrics &&
      !state.instrumentalLyrics &&
      state.lyrics.isNotEmpty;

  bool _shouldRunLyricClock(MelodyState state) =>
      state.playing &&
      _hasDisplayableLyrics(state) &&
      _tickerModeEnabled &&
      _appActive;

  void _syncLyricClockTimer(MelodyState state) {
    if (!_shouldRunLyricClock(state)) {
      _lyricClockTimer?.cancel();
      _lyricClockTimer = null;
      _activeLyricFps = 0;
      return;
    }
    final fps = state.lyricFrameRate.clamp(15, 60);
    if (_lyricClockTimer != null && _activeLyricFps == fps) return;
    _lyricClockTimer?.cancel();
    _activeLyricFps = fps;
    final frameInterval = Duration(microseconds: (1000000 / fps).round());
    _lyricClockTimer = Timer.periodic(
      frameInterval,
      (_) => _tickLyricClock(),
    );
  }

  void _tickLyricClock() {
    final state = melodyState;
    if (!mounted || state == null || !_shouldRunLyricClock(state)) return;
    // The player's general position stream may update only every 200 ms on
    // long tracks. Poll player.position at the user's lyric frame cap via a
    // throttled timer instead of a vsync Ticker so 120 Hz screens do not
    // composite idle display frames between lyric samples.
    final position =
        state.player.position - Duration(milliseconds: state.lyricDelayMs);
    lyricClock.value = position;
    final nextActive = _activeLyricIndex(state.lyrics, position);
    final nextMask = _overlappingVocalMask(
      state.lyrics,
      nextActive,
      position,
    );
    if (nextActive != liveActive ||
        nextMask != liveActiveMask ||
        liveTrackId != state.current.id) {
      liveActive = nextActive;
      liveActiveMask = nextMask;
      liveTrackId = state.current.id;
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleDockHide();
    lyricClock = ValueNotifier(Duration.zero);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (_appActive == active) return;
    _appActive = active;
    final currentState = melodyState;
    if (currentState != null) {
      _syncLyricClockTimer(currentState);
    }
  }

  static int _activeLyricIndex(List<LyricLine> lines, Duration position) {
    if (lines.isEmpty || position < lines.first.start) return -1;
    final index = LyricsParser.activeLine(lines, position);
    if (index >= 0 &&
        lines[index].isInterlude &&
        position >= lines[index].end) {
      return -1;
    }
    return index;
  }

  static bool _isOverlappingVocalLine(
    LyricLine line,
    int index,
    int active,
    Duration position,
  ) =>
      index < active &&
      active - index <= 8 &&
      line.isVocalActiveAt(position) &&
      (line.words.isNotEmpty ||
          line.backgroundWords.isNotEmpty ||
          line.agent != null ||
          line.alignRight);

  static int _overlappingVocalMask(
    List<LyricLine> lines,
    int active,
    Duration position,
  ) {
    if (active <= 0) return 0;
    var mask = 0;
    final minIndex = math.max(0, active - 8);
    for (var i = minIndex; i < active; i++) {
      if (_isOverlappingVocalLine(lines[i], i, active, position)) {
        mask |= 1 << (active - i);
      }
    }
    return mask;
  }

  static int _scrollAnchorIndex(
    List<LyricLine> lines,
    int active,
    Duration position,
  ) {
    if (active <= 0) return active;
    final minIndex = math.max(0, active - 8);
    for (var i = minIndex; i < active; i++) {
      if (_isOverlappingVocalLine(lines[i], i, active, position)) {
        return i;
      }
    }
    return active;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerModeEnabled = TickerMode.valuesOf(context).enabled;
    melodyState = MelodyScope.of(context);
    final state = melodyState!;
    _syncLyricClockTimer(state);
    if (_hasDisplayableLyrics(state)) {
      final position =
          state.player.position - Duration(milliseconds: state.lyricDelayMs);
      lyricClock.value = position;
      liveActive = _activeLyricIndex(state.lyrics, position);
      liveActiveMask = _overlappingVocalMask(
        state.lyrics,
        liveActive,
        position,
      );
    } else {
      liveActive = -1;
      liveActiveMask = 0;
    }
    liveTrackId = state.current.id;
    _scheduleDockHide();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    resumeTimer?.cancel();
    dockIdleTimer?.cancel();
    dockBlurTimer?.cancel();
    _lyricClockTimer?.cancel();
    _lyricClockTimer = null;
    lineMotion.dispose();
    lyricClock.dispose();
    controller.dispose();
    super.dispose();
  }

  GlobalKey lyricItemKey(String trackId, LyricLine line, int index) {
    if (keyedTrackId != trackId) {
      keyedTrackId = trackId;
      lyricItemKeys.clear();
    }
    final id = '${line.start.inMicroseconds}-$index';
    return lyricItemKeys.putIfAbsent(id, GlobalKey.new);
  }

  void moveLinesTo(double target, int activeIndex) {
    final state = melodyState;
    if (state == null || !controller.hasClients) return;
    final position = controller.position;
    final end = target.clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    final delta = end - position.pixels;
    if (delta.abs() < .25) return;
    position.jumpTo(end);
    lineMotion.value = _LyricLineMotion(
      serial: ++motionSerial,
      offset: delta,
      activeIndex: activeIndex,
      mass: state.lyricScrollMass,
      stiffness: state.lyricScrollStiffness,
      damping: state.lyricScrollDamping,
    );
  }

  void cancelLineMotion() {
    lineMotion.value = _LyricLineMotion(
      serial: ++motionSerial,
      offset: 0,
      activeIndex: liveActive,
      mass: 1,
      stiffness: 210,
      damping: 25,
      cancel: true,
    );
  }

  void autoScroll(
    int index,
    List<LyricLine> lyrics,
    String trackId,
    double topInset, [
    int materializeAttempt = 0,
  ]) {
    if (index < 0 ||
        index >= lyrics.length ||
        index == lastIndex ||
        userScrolling ||
        !controller.hasClients) {
      return;
    }
    final request = ++scrollRequest;
    final previousIndex = lastIndex;
    lastIndex = index;
    final itemContext = lyricItemKey(
      trackId,
      lyrics[index],
      index,
    ).currentContext;
    if (itemContext == null) {
      lastIndex = previousIndex;
      if (materializeAttempt >= 2) return;
      // A variable-height ListView lazily builds children. During dense lyrics
      // the active index may outrun that range, so first move to an estimated
      // offset to materialize it, then refine with its real RenderObject.
      final estimatedTarget =
          topInset +
          index * estimatedLyricExtent -
          controller.position.viewportDimension * .34;
      cancelLineMotion();
      controller.jumpTo(
        estimatedTarget.clamp(0, controller.position.maxScrollExtent),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && request == scrollRequest) {
          autoScroll(index, lyrics, trackId, topInset, materializeAttempt + 1);
        }
      });
      return;
    }
    final renderObject = itemContext.findRenderObject();
    if (renderObject == null) return;
    final viewport = RenderAbstractViewport.of(renderObject);
    final target = viewport.getOffsetToReveal(renderObject, .38).offset;
    moveLinesTo(target, index);
  }

  @override
  Widget build(BuildContext context) {
    final state = MelodyScope.of(context);
    _syncLyricClockTimer(state);
    final embedded = widget.embedded;
    final systemPadding = MediaQuery.paddingOf(context);
    final lyricsViewportTop = embedded
        ? 0.0
        : systemPadding.top + kToolbarHeight;
    final lyricsListTopPadding = embedded ? 48.0 : lyricsViewportTop + 34.0;
    final lyricPosition = lyricClock.value;
    final active = liveActive;
    final scrollAnchor = _scrollAnchorIndex(
      state.lyrics,
      active,
      lyricPosition,
    );
    if (_hasDisplayableLyrics(state)) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => autoScroll(
          scrollAnchor,
          state.lyrics,
          state.current.id,
          lyricsListTopPadding,
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final lyricInk = _albumLyricInk(state.coverPalette, isDark);
    final contrastBase = isDark ? Colors.black : Colors.white;
    final body = Stack(
      children: [
        if (!embedded && state.gradientPlayerBackground)
          Positioned.fill(
            child: RepaintBoundary(
              child: AlbumBackground(
                singleColor: state.singleColorPlayerBackground,
                colors: state.flowPalette,
                trackId: state.current.id,
                coverUrl: state.current.coverUrl,
                lowPower: state.efficientRendering,
                animate: state.playing,
              ),
            ),
          ),
        if (!embedded && state.gradientPlayerBackground)
          Positioned.fill(
            child: IgnorePointer(
              child: ColoredBox(
                color: contrastBase.withValues(
                  alpha: isDark
                      ? (state.singleColorPlayerBackground ? .26 : .08)
                      : 0,
                ),
              ),
            ),
          ),
        Positioned.fill(
          child: NotificationListener<ScrollNotification>(
            onNotification: (event) {
              if (event is ScrollStartNotification &&
                  event.dragDetails != null) {
                userDragOffset = 0;
                _wakeDock();
              }
              if (event is ScrollUpdateNotification &&
                  event.dragDetails != null) {
                _wakeDock();
                userDragOffset += (event.scrollDelta ?? 0).abs();
                if (userDragOffset >= 18) {
                  if (!userScrolling) {
                    cancelLineMotion();
                    userScrolling = true;
                  }
                  resumeTimer?.cancel();
                }
                if (!showLocateButton && userDragOffset >= 84) {
                  setState(() => showLocateButton = true);
                }
              }
              if (event is ScrollEndNotification) {
                _scheduleDockHide();
                if (userScrolling) {
                  resumeTimer?.cancel();
                  resumeTimer = Timer(const Duration(seconds: 3), () {
                    if (mounted) {
                      setState(() {
                        userScrolling = false;
                        showLocateButton = false;
                        userDragOffset = 0;
                        lastIndex = -1;
                      });
                    }
                  });
                }
              }
              return false;
            },
            child: state.loadingLyrics
                ? const Center(child: MorphingLoadingIndicator())
                : state.instrumentalLyrics
                ? InstrumentalLyricStage(
                    playing: state.playing,
                    compact: embedded,
                  )
                : state.lyrics.isEmpty
                ? const Center(child: Text('暂未找到歌词，可从右上角选择其他匹配'))
                : ListView.builder(
                    controller: controller,
                    // Keeping five screens of animated lyric rows alive was
                    // expensive on older GPUs. A little over one screen still
                    // makes fast scrolling feel immediate without heating the
                    // device through off-screen karaoke repaints.
                    cacheExtent: MediaQuery.sizeOf(context).height * 1.35,
                    padding: EdgeInsets.fromLTRB(
                      embedded ? 32 : 28,
                      lyricsListTopPadding,
                      embedded ? 36 : 28,
                      (embedded ? 160 : 240) + systemPadding.bottom,
                    ),
                    itemCount: state.lyrics.length,
                    itemBuilder: (context, index) {
                      final line = state.lyrics[index];
                      final lineDurationMs = math.max(
                        1,
                        (line.effectiveEnd - line.start).inMilliseconds,
                      );
                      final cadenceMs = index + 1 < state.lyrics.length
                          ? math.max(
                              1,
                              (state.lyrics[index + 1].start - line.start)
                                  .inMilliseconds,
                            )
                          : lineDurationMs;
                      final isLineOnly =
                          line.words.isEmpty || !state.karaokeLyrics;
                      final scaleDuration = Duration(
                        milliseconds: isLineOnly
                            ? (cadenceMs * .24).round().clamp(190, 280)
                            : (cadenceMs * .32).round().clamp(260, 400),
                      );
                      const scaleCurve = Cubic(.22, .68, .18, 1);
                      final overlappingActive = _isOverlappingVocalLine(
                        line,
                        index,
                        active,
                        lyricPosition,
                      );
                      final selected =
                          overlappingActive ||
                          (index == active &&
                              lyricPosition >= line.start &&
                              (!line.isInterlude || lyricPosition < line.end));
                      final completed =
                          !line.isInterlude &&
                          !selected &&
                          (lyricPosition >= line.effectiveEnd ||
                              (active >= 0 && index < active));
                      final adjacent =
                          active >= 0 && (index - active).abs() == 1;
                      final wordTracking =
                          selected ||
                          adjacent ||
                          (!line.isInterlude &&
                              lyricPosition >= line.start &&
                              lyricPosition <=
                                  line.effectiveEnd +
                                      const Duration(milliseconds: 500));
                      // Dense lyrics enter quickly enough to keep up, while
                      // long phrases retain a calm transition. The incoming
                      // row is deliberately a little faster than the row
                      // being released.
                      final enterMs = (cadenceMs * .20).round().clamp(75, 245);
                      final exitMs = (cadenceMs * .29).round().clamp(120, 360);
                      final opacityDuration = Duration(
                        milliseconds: (cadenceMs * .28).round().clamp(220, 360),
                      );
                      final lineAccent = albumLyricRoleColor(
                        state.coverPalette,
                        isDark,
                        line.alignRight ? 1 : 0,
                      );
                      final harmonyAccent = albumLyricRoleColor(
                        state.coverPalette,
                        isDark,
                        2,
                      );
                      final rowOpacity = selected
                          ? 1.0
                          : index == active - 1
                          ? .94
                          : index == active + 1
                          ? .76
                          : completed
                          ? .86
                          : .56;
                      final isGlowWhite =
                          state.lyricHighlightStyle ==
                          LyricHighlightStyle.glowWhite;
                      final selectedColor = isGlowWhite
                          ? (isDark ? Colors.white : const Color(0xff121216))
                          : lineAccent;
                      final unselectedColor = isGlowWhite
                          ? (isDark
                                ? Colors.white.withValues(alpha: .36)
                                : const Color(
                                    0xff121216,
                                  ).withValues(alpha: .38))
                          : lyricInk;
                      final targetLineStyle =
                          (Theme.of(context).textTheme.titleLarge ??
                                  const TextStyle(fontSize: 22))
                              .copyWith(
                                fontWeight: selected
                                    ? MelodyScope.of(context).emphasisWeight
                                    : MelodyScope.of(context).normalWeight,
                                color: selected || completed
                                    ? selectedColor
                                    : unselectedColor,
                                shadows: selected && isDark
                                    ? [
                                        Shadow(
                                          color:
                                              (isGlowWhite
                                                      ? Colors.white
                                                      : lineAccent)
                                                  .withValues(
                                                    alpha: isGlowWhite
                                                        ? .75
                                                        : .40,
                                                  ),
                                          blurRadius: 16,
                                        ),
                                        Shadow(
                                          color: lineAccent.withValues(
                                            alpha: isGlowWhite ? .45 : .25,
                                          ),
                                          blurRadius: 28,
                                        ),
                                      ]
                                    : const [],
                                height: 1.25,
                              );
                      return Container(
                        key: lyricItemKey(state.current.id, line, index),
                        constraints: BoxConstraints(
                          minHeight: line.isInterlude
                              ? 0
                              : line.text.isEmpty
                              ? 62
                              : 94,
                        ),
                        // Reserve space on the side the active scale grows
                        // toward. The animation remains unchanged while its
                        // painted bounds stay inside the screen.
                        padding: EdgeInsets.only(
                          top: line.isInterlude ? 0 : 10,
                          bottom: line.isInterlude ? 0 : 10,
                          left: line.alignRight ? 36 : 0,
                          right: line.alignRight ? 0 : 36,
                        ),
                        child: line.isInterlude
                            ? _LyricLineSpringShift(
                                motion: lineMotion,
                                index: index,
                                scrollListenable: controller,
                                edgeBlurEnabled: state.lyricBlur,
                                topClearStart: lyricsViewportTop + 68,
                                topFadeSpan: 96,
                                bottomClearEnd:
                                    MediaQuery.sizeOf(context).height -
                                    (((embedded || !dockVisible) ? 96 : 168) +
                                        systemPadding.bottom),
                                bottomFadeSpan: 120,
                                child: AnimatedSize(
                                  duration: const Duration(milliseconds: 420),
                                  curve: const Cubic(.2, 0, 0, 1),
                                  alignment: Alignment.centerLeft,
                                  child: selected
                                      ? Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 18,
                                          ),
                                          child: AnimatedOpacity(
                                            duration: const Duration(
                                              milliseconds: 280,
                                            ),
                                            curve: Curves.easeOutCubic,
                                            opacity: 1,
                                            child: InterludeWait(
                                              active: true,
                                              playing: state.playing,
                                              start: line.start,
                                              end: line.end,
                                              positionListenable: lyricClock,
                                              colors: state.coverPalette,
                                            ),
                                          ),
                                        )
                                      : const SizedBox(
                                          width: double.infinity,
                                          height: 0,
                                        ),
                                ),
                              )
                            : _LyricLineSpringShift(
                                motion: lineMotion,
                                index: index,
                                scrollListenable: controller,
                                edgeBlurEnabled: state.lyricBlur,
                                topClearStart: lyricsViewportTop + 68,
                                topFadeSpan: 96,
                                bottomClearEnd:
                                    MediaQuery.sizeOf(context).height -
                                    (((embedded || !dockVisible) ? 96 : 168) +
                                        systemPadding.bottom),
                                bottomFadeSpan: 120,
                                child: _LyricSpringPulse(
                                  active: selected,
                                  enterDuration: Duration(
                                    milliseconds: enterMs,
                                  ),
                                  exitDuration: Duration(milliseconds: exitMs),
                                  child: AnimatedScale(
                                    scale: selected
                                        ? 1.10
                                        : index == active - 1
                                        ? .90
                                        : adjacent
                                        ? .84
                                        : .75,
                                    alignment: line.alignRight
                                        ? Alignment.centerRight
                                        : Alignment.centerLeft,
                                    duration: scaleDuration,
                                    curve: scaleCurve,
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(18),
                                      onTap: () => state.seek(
                                        line.start +
                                            Duration(
                                              milliseconds: state.lyricDelayMs,
                                            ),
                                      ),
                                      child: AnimatedOpacity(
                                        duration: opacityDuration,
                                        curve: Curves.easeOutCubic,
                                        opacity: rowOpacity,
                                        child: Column(
                                          crossAxisAlignment: line.alignRight
                                              ? CrossAxisAlignment.end
                                              : CrossAxisAlignment.start,
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                            children: [
                                              if (line.text.isNotEmpty)
                                                if (line.words.isNotEmpty &&
                                                    state.karaokeLyrics &&
                                                    (!state.lyricLazyKaraokeMount ||
                                                        wordTracking))
                                                  KaraokeWords(
                                                    words: line.words,
                                                    positionListenable: lyricClock,
                                                    tracking: wordTracking,
                                                    alignment: line.alignRight
                                                        ? WrapAlignment.end
                                                        : WrapAlignment.start,
                                                    accentColor: lineAccent,
                                                    inkColor: lyricInk,
                                                    highlightStyle:
                                                        state.lyricHighlightStyle,
                                                    showRuby: state.showRuby,
                                                  )
                                                else
                                                  TweenAnimationBuilder<Color?>(
                                                    tween: ColorTween(
                                                      begin:
                                                          selected || completed
                                                          ? selectedColor
                                                          : unselectedColor,
                                                      end: selected || completed
                                                          ? selectedColor
                                                          : unselectedColor,
                                                    ),
                                                    duration: Duration(
                                                      milliseconds: selected
                                                          ? 170
                                                          : 210,
                                                    ),
                                                    curve: Curves.easeOutCubic,
                                                    builder:
                                                        (
                                                          context,
                                                          animatedColor,
                                                          _,
                                                        ) {
                                                          final animatedStyle =
                                                              targetLineStyle
                                                                  .copyWith(
                                                                    color:
                                                                        animatedColor ??
                                                                        targetLineStyle
                                                                            .color,
                                                                    shadows:
                                                                        selected &&
                                                                            isDark
                                                                        ? [
                                                                            Shadow(
                                                                              color:
                                                                                  (isGlowWhite
                                                                                          ? Colors.white
                                                                                          : lineAccent)
                                                                                      .withValues(
                                                                                        alpha: isGlowWhite
                                                                                            ? .65
                                                                                            : .36,
                                                                                      ),
                                                                              blurRadius: 12,
                                                                            ),
                                                                            Shadow(
                                                                              color: lineAccent.withValues(
                                                                                alpha: isGlowWhite
                                                                                    ? .38
                                                                                    : .22,
                                                                              ),
                                                                              blurRadius: 20,
                                                                            ),
                                                                          ]
                                                                        : const [],
                                                                  );
                                                          return state.showRuby &&
                                                                  (line.words.any(
                                                                        (
                                                                          word,
                                                                        ) => word
                                                                            .ruby
                                                                            .isNotEmpty,
                                                                      ) ||
                                                                      line
                                                                          .ruby
                                                                          .isNotEmpty)
                                                              ? _StaticRubyWords(
                                                                  words: line
                                                                      .words,
                                                                  fallbackText:
                                                                      line.text,
                                                                  fallbackRuby:
                                                                      line.ruby,
                                                                  style:
                                                                      animatedStyle,
                                                                  rubyWeight:
                                                                      MelodyScope.of(
                                                                        context,
                                                                      ).normalWeight,
                                                                  alignment:
                                                                      line.alignRight
                                                                      ? WrapAlignment
                                                                            .end
                                                                      : WrapAlignment
                                                                            .start,
                                                                )
                                                              : Text(
                                                                  line.text,
                                                                  textAlign:
                                                                      line.alignRight
                                                                      ? TextAlign
                                                                            .right
                                                                      : TextAlign
                                                                            .left,
                                                                  style:
                                                                      animatedStyle,
                                                                );
                                                        },
                                                  ),
                                              if (!line.isInterlude &&
                                                  line.backgroundText != null &&
                                                  line.backgroundText!.isNotEmpty)
                                                Padding(
                                                  padding: EdgeInsets.only(
                                                    top: line.text.isEmpty ? 0 : 4,
                                                  ),
                                                  child:
                                                      line
                                                              .backgroundWords
                                                              .isNotEmpty &&
                                                          state.karaokeLyrics &&
                                                          (!state.lyricLazyKaraokeMount ||
                                                              wordTracking)
                                                      ? KaraokeWords(
                                                          words: line
                                                              .backgroundWords,
                                                          positionListenable:
                                                              lyricClock,
                                                          tracking: wordTracking,
                                                          alignment:
                                                              line.alignRight
                                                              ? WrapAlignment.end
                                                              : WrapAlignment
                                                                    .start,
                                                          runSpacing: 2,
                                                          background: true,
                                                          accentColor:
                                                              harmonyAccent,
                                                          inkColor: lyricInk,
                                                          highlightStyle: state
                                                              .lyricHighlightStyle,
                                                          showRuby: state.showRuby,
                                                        )
                                                      : () {
                                                          final bgStyle = Theme.of(
                                                            context,
                                                          ).textTheme.titleMedium
                                                              ?.copyWith(
                                                                color:
                                                                    (selected ||
                                                                            completed
                                                                        ? harmonyAccent
                                                                        : lyricInk)
                                                                        .withValues(
                                                                          alpha:
                                                                              .82,
                                                                        ),
                                                                fontWeight:
                                                                    MelodyScope.of(
                                                                      context,
                                                                    ).normalWeight,
                                                              );
                                                          if (state.showRuby &&
                                                              (line.backgroundWords
                                                                      .any(
                                                                        (word) =>
                                                                            word
                                                                                .ruby
                                                                                .isNotEmpty,
                                                                      ) ||
                                                                  line
                                                                      .backgroundRuby
                                                                      .isNotEmpty)) {
                                                            return _StaticRubyWords(
                                                              words: line
                                                                  .backgroundWords,
                                                              fallbackText: line
                                                                  .backgroundText,
                                                              fallbackRuby: line
                                                                  .backgroundRuby,
                                                              style:
                                                                  bgStyle ??
                                                                  const TextStyle(),
                                                              rubyWeight:
                                                                  MelodyScope.of(
                                                                    context,
                                                                  ).normalWeight,
                                                              alignment:
                                                                  line.alignRight
                                                                  ? WrapAlignment
                                                                        .end
                                                                  : WrapAlignment
                                                                        .start,
                                                              background: true,
                                                            );
                                                          }
                                                          return Text(
                                                            line.backgroundText!,
                                                            textAlign:
                                                                line.alignRight
                                                                ? TextAlign.right
                                                                : TextAlign.left,
                                                            style: bgStyle,
                                                          );
                                                        }(),
                                                ),
                                            if (!line.isInterlude &&
                                                state.showTranslation &&
                                                line.translation != null)
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                  top: 5,
                                                ),
                                                child: Text(
                                                  line.translation!,
                                                  textAlign: line.alignRight
                                                      ? TextAlign.right
                                                      : TextAlign.left,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .bodyMedium
                                                      ?.copyWith(
                                                        color: lyricInk
                                                            .withValues(
                                                              alpha: .80,
                                                            ),
                                                      ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                      );
                    },
                  ),
          ),
        ),
        if (!embedded) ...[
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: lyricsViewportTop + 28,
            child: _EdgeScrim(
              fromTop: true,
              tint: contrastBase.withValues(alpha: isDark ? .20 : .14),
            ),
          ),
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: 104 + systemPadding.bottom,
            child: _EdgeScrim(
              fromTop: false,
              tint: contrastBase.withValues(alpha: isDark ? .20 : .14),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 12 + systemPadding.bottom,
            child: IgnorePointer(
              ignoring: !dockVisible,
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (_) => _wakeDock(),
                child: AnimatedSlide(
                  offset: dockVisible ? Offset.zero : const Offset(0, 1.45),
                  duration: Duration(milliseconds: dockVisible ? 380 : 420),
                  curve: dockVisible
                      ? const Cubic(.22, .68, .18, 1)
                      : Curves.easeInOutCubic,
                  child: AnimatedOpacity(
                    opacity: dockVisible ? 1 : 0,
                    duration: Duration(milliseconds: dockVisible ? 260 : 340),
                    curve: Curves.easeOutCubic,
                    child: _GlassSurface(
                      enabled: state.lyricBlur && (dockVisible || dockKeepBlur),
                      borderRadius: BorderRadius.circular(28),
                      surfaceAlpha: .44,
                      blurSigma: state.efficientRendering ? 10 : 16,
                      child: Material(
                        color: Color.lerp(
                          isDark ? Colors.black : Colors.white,
                          lyricInk,
                          .12,
                        )!.withValues(alpha: isDark ? .42 : .52),
                        elevation: 0,
                        shape: RoundedSuperellipseBorder(
                          borderRadius: BorderRadius.circular(28),
                          side: BorderSide(
                            color: lyricInk.withValues(
                              alpha: isDark ? .18 : .24,
                            ),
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              _MiniSwipeSkip(
                                onSkip: state.skip,
                                clipWhenSliding: false,
                                child: Cover(
                                  track: state.current,
                                  size: 48,
                                  radius: 14,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _PlaybackTimelineBuilder(
                                  state: state,
                                  builder: (context, timeline) =>
                                      M3EWavyProgressIndicator(
                                        indeterminate: state.preparingPlayback,
                                        value:
                                            timeline.duration.inMilliseconds ==
                                                0
                                            ? 0
                                            : (timeline
                                                          .position
                                                          .inMilliseconds /
                                                      timeline
                                                          .duration
                                                          .inMilliseconds)
                                                  .clamp(0, 1),
                                        onChanged: state.preparingPlayback
                                            ? null
                                            : (v) => state.seek(
                                                Duration(
                                                  milliseconds:
                                                      (timeline
                                                                  .duration
                                                                  .inMilliseconds *
                                                              v)
                                                          .round(),
                                                ),
                                              ),
                                        animate:
                                            dockVisible &&
                                            (state.playing ||
                                                state.preparingPlayback),
                                        trackColor: Color.lerp(
                                          isDark ? Colors.black : Colors.white,
                                          lyricInk,
                                          .24,
                                        ),
                                      ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              ExpressiveIconButton(
                                onPressed: state.togglePlay,
                                selected: state.playing,
                                backgroundColor: lyricInk,
                                foregroundColor: isDark
                                    ? Colors.black
                                    : Colors.white,
                                icon: Icon(
                                  state.playing
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
        Positioned(
          right: 20,
          bottom: (embedded ? 20 : 92) + systemPadding.bottom,
          child: IgnorePointer(
            ignoring: !(showLocateButton && state.lyrics.isNotEmpty),
            child: AnimatedScale(
              scale: showLocateButton && state.lyrics.isNotEmpty ? 1 : .88,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: AnimatedOpacity(
                opacity: showLocateButton && state.lyrics.isNotEmpty ? 1 : 0,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                child: _GlassSurface(
                  enabled:
                      state.lyricBlur &&
                      showLocateButton &&
                      state.lyrics.isNotEmpty,
                  borderRadius: BorderRadius.circular(16),
                  blurSigma: state.efficientRendering ? 10 : 16,
                  child: Material(
                    color: Color.lerp(
                      isDark ? Colors.black : Colors.white,
                      lyricInk,
                      .12,
                    )!.withValues(alpha: isDark ? .42 : .52),
                    elevation: 0,
                    shape: RoundedSuperellipseBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(
                        color: lyricInk.withValues(alpha: isDark ? .18 : .24),
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () {
                        resumeTimer?.cancel();
                        setState(() {
                          userScrolling = false;
                          showLocateButton = false;
                          userDragOffset = 0;
                          lastIndex = -1;
                        });
                      },
                      child: Tooltip(
                        message: '回到当前歌词',
                        child: SizedBox.square(
                          dimension: 44,
                          child: Center(
                            child: Icon(
                              Icons.my_location_rounded,
                              size: 20,
                              color: lyricInk,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
    if (embedded) return body;
    return Scaffold(
      backgroundColor: scheme.surface,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        // Let the album-derived lyric background continue behind the status
        // bar and toolbar. A translucent vertical scrim keeps the title
        // readable without introducing the hard colour seam of an opaque bar.
        backgroundColor: Colors.transparent,
        foregroundColor: lyricInk,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
          statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        ),
        title: Column(
          children: [
            Text(
              state.current.title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: MelodyScope.of(context).emphasisWeight,
                color: lyricInk,
              ),
            ),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _triggerArtistSearchFromPlayer(
                context,
                state,
                state.current.artist,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        state.current.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(color: lyricInk.withValues(alpha: .72)),
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 14,
                      color: lyricInk.withValues(alpha: .65),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        centerTitle: true,
        actions: [
          IconButton(
            onPressed: () => _lyricPickerSheet(context),
            tooltip: '选择歌词',
            color: lyricInk,
            icon: const Icon(Icons.tune_rounded),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: body,
    );
  }
}

class _PlaybackTimelineBuilder extends StatelessWidget {
  const _PlaybackTimelineBuilder({required this.state, required this.builder});

  final MelodyState state;
  final Widget Function(BuildContext context, PlaybackTimeline timeline)
  builder;

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<PlaybackTimeline>(
        valueListenable: state.playbackTimeline,
        // 进度每秒刷新多次，隔离重绘避免牵连整个播放栏。
        builder: (context, timeline, _) =>
            RepaintBoundary(child: builder(context, timeline)),
      );
}

class _MiniPlaybackProgress extends StatelessWidget {
  const _MiniPlaybackProgress({required this.value, this.color});

  final double value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = color ?? scheme.primary;
    return Semantics(
      label: '播放进度',
      value: '${(value * 100).round()}%',
      child: SizedBox(
        height: 9,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final markerLeft = (constraints.maxWidth * value - 1)
                .clamp(0.0, constraints.maxWidth - 2)
                .toDouble();
            return Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(
                  height: 3,
                  decoration: BoxDecoration(
                    color: foreground.withValues(alpha: .18),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                FractionallySizedBox(
                  widthFactor: value,
                  child: Container(
                    height: 4,
                    decoration: BoxDecoration(
                      color: foreground,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                if (value > 0)
                  Positioned(
                    left: markerLeft,
                    child: Container(
                      width: 2,
                      height: 9,
                      decoration: BoxDecoration(
                        color: foreground,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Adds a restrained, transient lyric-line pulse without changing the line's
/// scale, alignment, or final position. Entering is intentionally quicker
/// than releasing, but both paths settle exactly at Offset.zero.
class _LyricSpringPulse extends StatefulWidget {
  const _LyricSpringPulse({
    required this.active,
    required this.enterDuration,
    required this.exitDuration,
    required this.child,
  });

  final bool active;
  final Duration enterDuration;
  final Duration exitDuration;
  final Widget child;

  @override
  State<_LyricSpringPulse> createState() => _LyricSpringPulseState();
}

class _LyricSpringPulseState extends State<_LyricSpringPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this);
  double _amplitude = 0;

  @override
  void didUpdateWidget(covariant _LyricSpringPulse oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active == widget.active) return;
    _amplitude = widget.active ? 1.8 : .65;
    _controller.duration = widget.active
        ? widget.enterDuration
        : widget.exitDuration;
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    child: widget.child,
    builder: (context, child) {
      final dy = (!_controller.isAnimating || _amplitude == 0)
          ? 0.0
          : () {
              final progress = Curves.easeOutCubic.transform(_controller.value);
              final damping = 1 - progress * .18;
              return -_amplitude * math.sin(math.pi * progress) * damping;
            }();
      return Transform.translate(offset: Offset(0, dy), child: child);
    },
  );
}

TextStyle _rubyTextStyleForBase(
  TextStyle baseStyle, {
  required FontWeight rubyWeight,
  required bool background,
  double opacityMultiplier = 0.88,
}) {
  final baseSize = baseStyle.fontSize ?? (background ? 16.0 : 22.0);
  final rubySize = (baseSize * 0.45).clamp(9.5, 13.5);
  final baseColor = baseStyle.color ?? Colors.white;
  return baseStyle.copyWith(
    fontSize: rubySize,
    height: 1.05,
    fontWeight: rubyWeight,
    color: baseColor.withValues(alpha: (baseColor.a * opacityMultiplier).clamp(0.0, 1.0)),
    shadows: const [],
  );
}

Widget _buildRubyWordSegments({
  required String text,
  required List<LyricRubySpan> ruby,
  required TextStyle baseStyle,
  required TextStyle rubyStyle,
}) {
  final spans =
      ruby
          .where((span) => span.text.trim().isNotEmpty)
          .toList()
        ..sort((a, b) => a.startIndex.compareTo(b.startIndex));
  if (spans.isEmpty) {
    return Text(text, style: baseStyle);
  }
  final first = spans.first;
  final firstStart = first.startIndex.clamp(0, text.length);
  final firstEnd = (first.endIndex ?? text.length).clamp(firstStart, text.length);
  if (spans.length == 1 && firstStart == 0 && firstEnd == text.length) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(1, 0, 1, 2),
          child: Text(first.text, style: rubyStyle),
        ),
        Text(text, style: baseStyle),
      ],
    );
  }
  final children = <Widget>[];
  var cursor = 0;
  for (final span in spans) {
    final start = span.startIndex.clamp(cursor, text.length);
    final end = (span.endIndex ?? text.length).clamp(start, text.length);
    if (start > cursor) {
      children.add(Text(text.substring(cursor, start), style: baseStyle));
    }
    if (end > start) {
      children.add(
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(1, 0, 1, 2),
              child: Text(span.text, style: rubyStyle),
            ),
            Text(text.substring(start, end), style: baseStyle),
          ],
        ),
      );
    }
    cursor = end;
  }
  if (cursor < text.length) {
    children.add(Text(text.substring(cursor), style: baseStyle));
  }
  if (children.length == 1) return children.first;
  return Row(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.end,
    children: children,
  );
}

class _StaticRubyWords extends StatelessWidget {
  const _StaticRubyWords({
    required this.words,
    required this.style,
    required this.rubyWeight,
    required this.alignment,
    this.background = false,
    this.fallbackText,
    this.fallbackRuby = const [],
  });

  final List<LyricWord> words;
  final TextStyle style;
  final FontWeight rubyWeight;
  final WrapAlignment alignment;
  final bool background;
  final String? fallbackText;
  final List<LyricRubySpan> fallbackRuby;

  static void _appendWrapPlain(
    List<Widget> children,
    String segment,
    TextStyle baseStyle,
  ) {
    if (segment.isEmpty) return;
    var cursor = 0;
    while (cursor < segment.length) {
      final spaceIdx = segment.indexOf(' ', cursor);
      if (spaceIdx < 0) {
        final tail = segment.substring(cursor);
        for (final rune in tail.runes) {
          children.add(Text(String.fromCharCode(rune), style: baseStyle));
        }
        break;
      }
      if (spaceIdx > cursor) {
        final chunk = segment.substring(cursor, spaceIdx);
        for (final rune in chunk.runes) {
          children.add(Text(String.fromCharCode(rune), style: baseStyle));
        }
      }
      children.add(Text(' ', style: baseStyle));
      cursor = spaceIdx + 1;
    }
  }

  @override
  Widget build(BuildContext context) {
    final baseStyle = style.copyWith(height: 1.25);
    final rubyStyle = _rubyTextStyleForBase(
      baseStyle,
      rubyWeight: rubyWeight,
      background: background,
    );
    final children = <Widget>[];
    if (words.isEmpty && fallbackText != null && fallbackRuby.isNotEmpty) {
      final text = fallbackText!;
      final spans =
          fallbackRuby
              .where((span) => span.text.trim().isNotEmpty)
              .toList()
            ..sort((a, b) => a.startIndex.compareTo(b.startIndex));
      var cursor = 0;
      for (final span in spans) {
        final start = span.startIndex.clamp(cursor, text.length);
        final end = (span.endIndex ?? text.length).clamp(start, text.length);
        if (start > cursor) {
          _appendWrapPlain(children, text.substring(cursor, start), baseStyle);
        }
        if (end > start) {
          children.add(
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(1, 0, 1, 2),
                  child: Text(span.text, style: rubyStyle),
                ),
                Text(text.substring(start, end), style: baseStyle),
              ],
            ),
          );
        }
        cursor = end;
      }
      if (cursor < text.length) {
        _appendWrapPlain(children, text.substring(cursor), baseStyle);
      }
    } else {
      for (var i = 0; i < words.length;) {
        final word = words[i];
        final compound = word.ruby.cast<LyricRubySpan?>().firstWhere(
          (span) => span != null && span.wordSpan > 1 && span.text.trim().isNotEmpty,
          orElse: () => null,
        );
        if (compound != null && i + 1 < words.length) {
          final spanCount = compound.wordSpan.clamp(1, words.length - i);
          final groupText = words
              .sublist(i, i + spanCount)
              .map((item) => item.text)
              .join();
          children.add(
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(1, 0, 1, 2),
                  child: Text(compound.text, style: rubyStyle),
                ),
                Text(groupText, style: baseStyle),
              ],
            ),
          );
          i += spanCount;
          continue;
        }
        if (word.ruby.isNotEmpty) {
          children.add(
            _buildRubyWordSegments(
              text: word.text,
              ruby: word.ruby,
              baseStyle: baseStyle,
              rubyStyle: rubyStyle,
            ),
          );
        } else {
          children.add(Text(word.text, style: baseStyle));
        }
        i++;
      }
    }
    return Wrap(
      clipBehavior: Clip.none,
      alignment: alignment,
      crossAxisAlignment: WrapCrossAlignment.end,
      runSpacing: background ? 4 : 6,
      children: children,
    );
  }
}

class KaraokeWords extends StatelessWidget {
  const KaraokeWords({
    super.key,
    required this.words,
    required this.positionListenable,
    required this.alignment,
    this.background = false,
    this.tracking = true,
    this.accentColor,
    this.inkColor,
    this.highlightStyle = LyricHighlightStyle.albumAdaptive,
    this.runSpacing = 3,
    this.showRuby = false,
  });
  final List<LyricWord> words;
  final ValueListenable<Duration> positionListenable;
  final WrapAlignment alignment;
  final bool background;
  final bool tracking;
  final Color? accentColor;
  final Color? inkColor;
  final LyricHighlightStyle highlightStyle;
  final double runSpacing;
  final bool showRuby;

  @override
  Widget build(BuildContext context) {
    final hasRuby = showRuby && words.any((word) => word.ruby.isNotEmpty);
    final children = <Widget>[];
    for (var i = 0; i < words.length;) {
      final word = words[i];
      if (hasRuby) {
        final compound = word.ruby.cast<LyricRubySpan?>().firstWhere(
          (span) =>
              span != null && span.wordSpan > 1 && span.text.trim().isNotEmpty,
          orElse: () => null,
        );
        if (compound != null && i + 1 < words.length) {
          final spanCount = compound.wordSpan.clamp(1, words.length - i);
          children.add(
            _CompoundRubyWordGroup(
              span: compound,
              words: words.sublist(i, i + spanCount),
              positionListenable: positionListenable,
              tracking: tracking,
              background: background,
              accentColor: accentColor,
              inkColor: inkColor,
              highlightStyle: highlightStyle,
            ),
          );
          i += spanCount;
          continue;
        }
      }
      children.add(
        _KaraokeWordFrame(
          word: word,
          positionListenable: positionListenable,
          tracking: tracking,
          background: background,
          accentColor: accentColor,
          inkColor: inkColor,
          highlightStyle: highlightStyle,
          showRuby: hasRuby,
        ),
      );
      i++;
    }
    return Wrap(
      clipBehavior: Clip.none,
      runSpacing: hasRuby ? (background ? 4 : 6) : runSpacing,
      alignment: alignment,
      crossAxisAlignment:
          hasRuby ? WrapCrossAlignment.end : WrapCrossAlignment.start,
      children: children,
    );
  }
}

class _CompoundRubyWordGroup extends StatefulWidget {
  const _CompoundRubyWordGroup({
    required this.span,
    required this.words,
    required this.positionListenable,
    required this.tracking,
    required this.background,
    required this.accentColor,
    required this.inkColor,
    required this.highlightStyle,
  });

  final LyricRubySpan span;
  final List<LyricWord> words;
  final ValueListenable<Duration> positionListenable;
  final bool tracking;
  final bool background;
  final Color? accentColor;
  final Color? inkColor;
  final LyricHighlightStyle highlightStyle;

  @override
  State<_CompoundRubyWordGroup> createState() => _CompoundRubyWordGroupState();
}

class _CompoundRubyWordGroupState extends State<_CompoundRubyWordGroup> {
  bool lit = false;

  @override
  void initState() {
    super.initState();
    if (widget.tracking) {
      widget.positionListenable.addListener(_syncPhase);
    }
    _syncPhase(notify: false);
  }

  @override
  void didUpdateWidget(covariant _CompoundRubyWordGroup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.positionListenable != widget.positionListenable ||
        oldWidget.tracking != widget.tracking) {
      if (oldWidget.tracking) {
        oldWidget.positionListenable.removeListener(_syncPhase);
      }
      if (widget.tracking) {
        widget.positionListenable.addListener(_syncPhase);
      }
    }
    _syncPhase(notify: false);
  }

  void _syncPhase({bool notify = true}) {
    final start = (widget.span.start ?? widget.words.first.start).inMilliseconds;
    final nextLit = widget.positionListenable.value.inMilliseconds >= start;
    if (nextLit == lit) return;
    if (notify && mounted) {
      setState(() => lit = nextLit);
    } else {
      lit = nextLit;
    }
  }

  @override
  void dispose() {
    if (widget.tracking) {
      widget.positionListenable.removeListener(_syncPhase);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final isGlowWhite = widget.highlightStyle == LyricHighlightStyle.glowWhite;
    final accent =
        widget.accentColor ??
        (widget.background ? scheme.tertiary : scheme.primary);
    final ink = widget.inkColor ?? scheme.onSurface;
    final playedColor = isGlowWhite
        ? (isDark ? Colors.white : const Color(0xff121216))
        : accent;
    final unplayedColor = isGlowWhite
        ? (isDark
              ? Colors.white.withValues(alpha: widget.background ? .28 : .36)
              : const Color(
                  0xff121216,
                ).withValues(alpha: widget.background ? .32 : .38))
        : ink.withValues(alpha: widget.background ? .42 : .50);
    final baseStyle =
        (widget.background
                ? Theme.of(context).textTheme.titleMedium
                : Theme.of(context).textTheme.titleLarge)!
            .copyWith(
              height: 1.25,
              color: lit ? playedColor : unplayedColor,
            );
    final rubyStyle = _rubyTextStyleForBase(
      baseStyle,
      rubyWeight: MelodyScope.of(context).normalWeight,
      background: widget.background,
      opacityMultiplier: lit ? .92 : .88,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(1, 0, 1, 3),
          child: Text(widget.span.text, style: rubyStyle),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: widget.words
              .map(
                (word) => _KaraokeWordFrame(
                  word: word,
                  positionListenable: widget.positionListenable,
                  tracking: widget.tracking,
                  background: widget.background,
                  accentColor: widget.accentColor,
                  inkColor: widget.inkColor,
                  highlightStyle: widget.highlightStyle,
                  showRuby: false,
                ),
              )
              .toList(growable: false),
        ),
      ],
    );
  }
}

/// Computes the vertical float translation for a karaoke word at [position].
/// Rise speed, hold span, descend speed, and peak amplitude scale dynamically
/// with the word's pronunciation duration (`end - start`) so long sustained
/// syllables glide up and settle back down gradually while short syllables move
/// briskly.
double lyricWordFloatOffset(
  Duration position,
  LyricWord word, {
  bool background = false,
}) {
  final startMs = word.start.inMilliseconds;
  final endMs = word.end.inMilliseconds;
  final durMs = endMs - startMs;
  if (durMs <= 0) return 0;
  final elapsedMs = position.inMilliseconds - startMs;
  if (elapsedMs <= 0) return 0;

  final dur = durMs.toDouble();
  final durationFactor = ((dur - 140.0) / 1400.0).clamp(0.0, 1.0);
  final maxLift =
      (background ? 1.5 : 2.0) + durationFactor * (background ? 0.8 : 1.1);
  final riseMs = (dur * 0.48).clamp(110.0, 1300.0);
  final fallMs = (dur * 0.62).clamp(170.0, 1550.0);
  final tailMs = (240.0 - dur * 0.08).clamp(110.0, 220.0);
  final finishMs = math.max(riseMs + fallMs + 20.0, dur + tailMs);
  if (elapsedMs >= finishMs) return 0;

  final fallStartMs = finishMs - fallMs;
  final double progress;
  if (elapsedMs < riseMs) {
    final u = (elapsedMs / riseMs).clamp(0.0, 1.0);
    progress = 0.5 * (1.0 - math.cos(u * math.pi));
  } else if (elapsedMs <= fallStartMs) {
    progress = 1.0;
  } else {
    final v = ((elapsedMs - fallStartMs) / fallMs).clamp(0.0, 1.0);
    progress = 0.5 * (1.0 + math.cos(v * math.pi));
  }
  return -maxLift * progress;
}

/// Returns the 0..1 color highlight progress for [word] at [position],
/// easing in along the same cosine rise curve as [lyricWordFloatOffset].
double lyricWordColorProgress(Duration position, LyricWord word) {
  final startMs = word.start.inMilliseconds;
  final endMs = word.end.inMilliseconds;
  final durMs = endMs - startMs;
  if (durMs <= 0) return position.inMilliseconds >= startMs ? 1.0 : 0.0;
  final elapsedMs = position.inMilliseconds - startMs;
  if (elapsedMs <= 0) return 0.0;
  if (elapsedMs >= durMs) return 1.0;
  final dur = durMs.toDouble();
  final riseMs = (dur * 0.48).clamp(110.0, 1300.0);
  final u = (elapsedMs / math.min(riseMs, dur)).clamp(0.0, 1.0);
  return 0.5 * (1.0 - math.cos(u * math.pi));
}

final _karaokeLatinLetterPattern = RegExp(r'[A-Za-z\u00C0-\u024F]');
final _karaokeCjkOrKanaPattern = RegExp(
  r'[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uac00-\ud7af]',
);

/// Returns true when [text] is a multi-letter Latin/English word that should
/// animate smoothly letter-by-letter instead of as a single block.
bool isKaraokeLatinWord(String text) {
  if (_karaokeCjkOrKanaPattern.hasMatch(text)) return false;
  return _karaokeLatinLetterPattern.allMatches(text).length >= 2;
}

/// Computes the staggered (start, end) window for the [letterIndex]-th
/// non-whitespace character in a [letterCount]-character Latin word.
({Duration start, Duration end}) karaokeLetterWindow(
  LyricWord word,
  int letterIndex,
  int letterCount,
) {
  final startMs = word.start.inMilliseconds;
  final durMs = math.max(1, word.end.inMilliseconds - startMs);
  if (letterCount <= 1) return (start: word.start, end: word.end);
  final denom = letterCount + 0.6;
  final startFrac = (letterIndex / denom).clamp(0.0, 1.0);
  final endFrac = ((letterIndex + 1.6) / denom).clamp(0.0, 1.0);
  final letterStartMs = startMs + (durMs * startFrac).round();
  final letterEndMs = math.max(
    letterStartMs + 1,
    startMs + (durMs * endFrac).round(),
  );
  return (
    start: Duration(milliseconds: letterStartMs),
    end: Duration(milliseconds: letterEndMs),
  );
}

class _KaraokeWordFrame extends StatefulWidget {
  const _KaraokeWordFrame({
    required this.word,
    required this.positionListenable,
    required this.tracking,
    required this.background,
    required this.accentColor,
    required this.inkColor,
    required this.highlightStyle,
    this.showRuby = false,
  });
  final LyricWord word;
  final ValueListenable<Duration> positionListenable;
  final bool tracking;
  final bool background;
  final Color? accentColor;
  final Color? inkColor;
  final LyricHighlightStyle highlightStyle;
  final bool showRuby;

  @override
  State<_KaraokeWordFrame> createState() => _KaraokeWordFrameState();
}

class _KaraokeWordFrameState extends State<_KaraokeWordFrame> {
  bool active = false;
  bool played = false;
  double floatDy = 0;
  double colorProgress = 0;
  bool letterSweepActive = false;
  Duration currentPos = Duration.zero;
  List<({String char, int letterIndex})> _latinChars = const [];
  int _latinLetterCount = 0;

  void _rebuildLatinMeta() {
    final canSplit =
        !(widget.showRuby && widget.word.ruby.isNotEmpty) &&
        isKaraokeLatinWord(widget.word.text);
    if (!canSplit) {
      _latinChars = const [];
      _latinLetterCount = 0;
      return;
    }
    final items = <({String char, int letterIndex})>[];
    var idx = 0;
    for (final rune in widget.word.text.runes) {
      final ch = String.fromCharCode(rune);
      if (ch.trim().isEmpty) {
        items.add((char: ch, letterIndex: -1));
      } else {
        items.add((char: ch, letterIndex: idx++));
      }
    }
    _latinChars = items;
    _latinLetterCount = idx;
  }

  bool _isLatinSweepInMotion(Duration nowDuration) {
    if (!widget.tracking || _latinLetterCount < 2) return false;
    final now = nowDuration.inMilliseconds;
    final start = widget.word.start.inMilliseconds;
    final end = widget.word.end.inMilliseconds;
    if (now < start) return false;
    if (now < end) return true;
    final lastWin = karaokeLetterWindow(
      widget.word,
      _latinLetterCount - 1,
      _latinLetterCount,
    );
    final lastDy = lyricWordFloatOffset(
      nowDuration,
      LyricWord('', lastWin.start, lastWin.end),
      background: widget.background,
    );
    return lastDy.abs() >= 0.05;
  }

  @override
  void initState() {
    super.initState();
    _rebuildLatinMeta();
    if (widget.tracking) {
      widget.positionListenable.addListener(_syncPlaybackPhase);
    }
    _syncPlaybackPhase(notify: false);
  }

  @override
  void didUpdateWidget(covariant _KaraokeWordFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.word.text != widget.word.text ||
        oldWidget.showRuby != widget.showRuby ||
        oldWidget.word.ruby.length != widget.word.ruby.length) {
      _rebuildLatinMeta();
    }
    if (oldWidget.positionListenable != widget.positionListenable ||
        oldWidget.tracking != widget.tracking) {
      if (oldWidget.tracking) {
        oldWidget.positionListenable.removeListener(_syncPlaybackPhase);
      }
      if (widget.tracking) {
        widget.positionListenable.addListener(_syncPlaybackPhase);
      }
    }
    _syncPlaybackPhase(notify: false);
  }

  void _syncPlaybackPhase({bool notify = true}) {
    final nowDuration = widget.positionListenable.value;
    final now = nowDuration.inMilliseconds;
    final start = widget.word.start.inMilliseconds;
    final end = widget.word.end.inMilliseconds;
    final nextActive = now >= start && now < end;
    final nextPlayed = now >= end;
    final nextLetterSweep = _isLatinSweepInMotion(nowDuration);
    final nextFloatDy = widget.tracking && !nextLetterSweep
        ? lyricWordFloatOffset(
            nowDuration,
            widget.word,
            background: widget.background,
          )
        : 0.0;
    final nextColorProgress = widget.tracking
        ? lyricWordColorProgress(nowDuration, widget.word)
        : (nextActive || nextPlayed ? 1.0 : 0.0);
    final letterTickChanged =
        nextLetterSweep &&
        (nowDuration - currentPos).abs() >= const Duration(milliseconds: 16);
    if (nextActive == active &&
        nextPlayed == played &&
        nextLetterSweep == letterSweepActive &&
        !letterTickChanged &&
        (nextFloatDy - floatDy).abs() < 0.05 &&
        (nextColorProgress - colorProgress).abs() < 0.015) {
      return;
    }
    void update() {
      active = nextActive;
      played = nextPlayed;
      floatDy = nextFloatDy;
      colorProgress = nextColorProgress;
      letterSweepActive = nextLetterSweep;
      currentPos = nowDuration;
    }

    if (notify && mounted) {
      setState(update);
    } else {
      update();
    }
  }

  @override
  void dispose() {
    if (widget.tracking) {
      widget.positionListenable.removeListener(_syncPlaybackPhase);
    }
    super.dispose();
  }

  List<Shadow> _wordShadows({
    required double glowStrength,
    required bool isGlowWhite,
    required bool isDark,
    required Color accent,
  }) {
    if (glowStrength <= 0.04) return const [];
    final strength = glowStrength.clamp(0.0, 1.0);
    return [
      Shadow(
        color:
            (isGlowWhite ? (isDark ? Colors.white : Colors.black87) : accent)
                .withValues(
                  alpha:
                      (isDark ? (widget.background ? .65 : .85) : .40) *
                      strength,
                ),
        blurRadius: widget.background ? 8 : 12,
      ),
      if (isGlowWhite)
        Shadow(
          color: accent.withValues(
            alpha: (isDark ? (widget.background ? .35 : .50) : .25) * strength,
          ),
          blurRadius: widget.background ? 18 : 24,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final isGlowWhite = widget.highlightStyle == LyricHighlightStyle.glowWhite;

    final style =
        (widget.background
                ? Theme.of(context).textTheme.titleMedium
                : Theme.of(context).textTheme.titleLarge)!
            .copyWith(height: 1.25);
    final accent =
        widget.accentColor ??
        (widget.background ? scheme.tertiary : scheme.primary);
    final ink = widget.inkColor ?? scheme.onSurface;

    final playedColor = isGlowWhite
        ? (isDark ? Colors.white : const Color(0xff121216))
        : accent;
    final unplayedColor = isGlowWhite
        ? (isDark
              ? Colors.white.withValues(alpha: widget.background ? .28 : .36)
              : const Color(
                  0xff121216,
                ).withValues(alpha: widget.background ? .32 : .38))
        : ink.withValues(alpha: widget.background ? .42 : .50);

    final scope = MelodyScope.of(context);
    final wordWeight = active || played
        ? scope.emphasisWeight
        : scope.normalWeight;

    if (letterSweepActive && _latinChars.isNotEmpty) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          for (final item in _latinChars)
            if (item.letterIndex < 0)
              Text(
                item.char,
                style: style.copyWith(
                  color: played ? playedColor : unplayedColor,
                  fontWeight: wordWeight,
                ),
              )
            else
              () {
                final win = karaokeLetterWindow(
                  widget.word,
                  item.letterIndex,
                  _latinLetterCount,
                );
                final subWord = LyricWord(item.char, win.start, win.end);
                final t = lyricWordColorProgress(currentPos, subWord);
                final dy = lyricWordFloatOffset(
                  currentPos,
                  subWord,
                  background: widget.background,
                );
                final letterActive =
                    currentPos >= win.start && currentPos < win.end;
                final glow = letterActive
                    ? t
                    : (dy.abs() > 0.1
                          ? (dy.abs() / 2.0).clamp(0.0, 1.0)
                          : 0.0);
                final letterColor = t <= 0.0
                    ? unplayedColor
                    : t >= 1.0
                    ? playedColor
                    : Color.lerp(unplayedColor, playedColor, t)!;
                return Transform.translate(
                  offset: Offset(0, dy),
                  child: Text(
                    item.char,
                    style: style.copyWith(
                      color: letterColor,
                      fontWeight: wordWeight,
                      shadows: _wordShadows(
                        glowStrength: glow,
                        isGlowWhite: isGlowWhite,
                        isDark: isDark,
                        accent: accent,
                      ),
                    ),
                  ),
                );
              }(),
        ],
      );
    }

    final color = colorProgress <= 0.0
        ? unplayedColor
        : colorProgress >= 1.0
        ? playedColor
        : Color.lerp(unplayedColor, playedColor, colorProgress)!;
    final glowStrength = active
        ? colorProgress
        : (floatDy.abs() > 0.1 ? (floatDy.abs() / 2.0).clamp(0.0, 1.0) : 0.0);
    final wordTextStyle = style.copyWith(
      color: color,
      fontWeight: wordWeight,
      // Active-word subtle halo / glow bloom following the lift curve.
      shadows: _wordShadows(
        glowStrength: glowStrength,
        isGlowWhite: isGlowWhite,
        isDark: isDark,
        accent: accent,
      ),
    );
    return Transform.translate(
      offset: Offset(0, floatDy),
      child: widget.showRuby && widget.word.ruby.isNotEmpty
          ? _buildRubyWordSegments(
              text: widget.word.text,
              ruby: widget.word.ruby,
              baseStyle: wordTextStyle,
              rubyStyle: _rubyTextStyleForBase(
                wordTextStyle,
                rubyWeight: scope.normalWeight,
                background: widget.background,
                opacityMultiplier: active || played ? .92 : .88,
              ),
            )
          : Text(widget.word.text, style: wordTextStyle),
    );
  }
}

class MorphingLoadingIndicator extends StatefulWidget {
  const MorphingLoadingIndicator({super.key, this.size = 48});

  final double size;

  @override
  State<MorphingLoadingIndicator> createState() =>
      _MorphingLoadingIndicatorState();
}

class _MorphingLoadingIndicatorState extends State<MorphingLoadingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2100),
  )..repeat();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: '正在加载',
    child: SizedBox.square(
      dimension: widget.size,
      child: CustomPaint(
        painter: _MorphingLoadingPainter(
          repaint: controller,
          progress: controller,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    ),
  );
}

class _MorphingLoadingPainter extends CustomPainter {
  _MorphingLoadingPainter({
    required Listenable repaint,
    required this.progress,
    required this.color,
  }) : super(repaint: repaint);

  final Animation<double> progress;
  final Color color;

  static const _profiles = <List<double>>[
    [1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1],
    [.72, .82, 1, .82, .72, .82, 1, .82, .72, .82, 1, .82],
    [1, .72, .82, 1, .72, .82, 1, .72, .82, 1, .72, .82],
    [.68, 1, .74, .88, 1, .72, .68, 1, .74, .88, 1, .72],
    [1, .78, .70, .78, 1, .78, .70, .78, 1, .78, .70, .78],
    [.74, .86, 1, .86, .74, .68, .74, .86, 1, .86, .74, .68],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final scaled = progress.value * _profiles.length;
    final current = scaled.floor() % _profiles.length;
    final next = (current + 1) % _profiles.length;
    final local = Curves.easeInOutCubic.transform(scaled - scaled.floor());
    final center = size.center(Offset.zero);
    final radius = size.shortestSide * .43;
    final points = <Offset>[];
    for (var i = 0; i < 12; i++) {
      final factor =
          _profiles[current][i] +
          (_profiles[next][i] - _profiles[current][i]) * local;
      final angle =
          -math.pi / 2 + i * math.pi * 2 / 12 + progress.value * math.pi * 2;
      final point =
          center + Offset(math.cos(angle), math.sin(angle)) * radius * factor;
      points.add(point);
    }
    final path = Path();
    final firstMid = Offset.lerp(points.last, points.first, .5)!;
    path.moveTo(firstMid.dx, firstMid.dy);
    for (var i = 0; i < points.length; i++) {
      final point = points[i];
      final next = points[(i + 1) % points.length];
      final midpoint = Offset.lerp(point, next, .5)!;
      path.quadraticBezierTo(point.dx, point.dy, midpoint.dx, midpoint.dy);
    }
    path.close();
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(covariant _MorphingLoadingPainter oldDelegate) =>
      oldDelegate.color != color;
}

class ExpressiveIconButton extends StatefulWidget {
  const ExpressiveIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.selected = false,
    this.tonal = false,
    this.size = 48,
    this.iconSize = 24,
    this.tooltip,
    this.backgroundColor,
    this.foregroundColor,
  });

  final Widget icon;
  final VoidCallback? onPressed;
  final bool selected;
  final bool tonal;
  final double size;
  final double iconSize;
  final String? tooltip;
  final Color? backgroundColor;
  final Color? foregroundColor;

  @override
  State<ExpressiveIconButton> createState() => _ExpressiveIconButtonState();
}

class _ExpressiveIconButtonState extends State<ExpressiveIconButton> {
  bool pressed = false;

  void setPressed(bool value) {
    if (pressed == value || widget.onPressed == null) return;
    setState(() => pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final background =
        widget.backgroundColor ??
        (widget.tonal ? scheme.secondaryContainer : scheme.primary);
    final foreground =
        widget.foregroundColor ??
        (widget.tonal ? scheme.onSecondaryContainer : scheme.onPrimary);
    final radius = pressed
        ? widget.size * .22
        : widget.selected
        ? widget.size * .3
        : widget.size / 2;
    final button = AnimatedContainer(
      width: widget.size,
      height: widget.size,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : Duration(milliseconds: pressed ? 100 : 220),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: widget.onPressed == null
            ? background.withValues(alpha: .38)
            : background,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: widget.onPressed,
          onTapDown: (_) => setPressed(true),
          onTapUp: (_) => setPressed(false),
          onTapCancel: () => setPressed(false),
          child: IconTheme(
            data: IconThemeData(color: foreground, size: widget.iconSize),
            child: Center(
              child: MotionSwap(identity: widget.selected, child: widget.icon),
            ),
          ),
        ),
      ),
    );
    final elasticButton = AnimatedScale(
      scale: pressed ? .96 : 1,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : Duration(milliseconds: pressed ? 100 : 260),
      curve: pressed ? Curves.easeOutCubic : Curves.easeOutBack,
      child: button,
    );
    return Semantics(
      button: true,
      selected: widget.selected,
      enabled: widget.onPressed != null,
      label: widget.tooltip,
      child: widget.tooltip == null
          ? elasticButton
          : Tooltip(message: widget.tooltip!, child: elasticButton),
    );
  }
}

enum SettingsSection {
  playback('播放与音质', '默认音质与播放偏好', Icons.play_circle_outline_rounded),
  lyrics('歌词与动画', '逐字、高斯模糊、弹簧与界面动画', Icons.lyrics_outlined),
  appearance('外观与主题', '主题模式、封面取色、背景与底栏', Icons.palette_outlined),
  performance('性能与存储', '高效渲染与本地存储说明', Icons.speed_rounded),
  account('账号与服务', '登录、同步与授权音源', Icons.account_circle_outlined),
  records('记录与关于', '聆听记录、隐私与版本信息', Icons.history_rounded);

  const SettingsSection(this.title, this.summary, this.icon);
  final String title;
  final String summary;
  final IconData icon;
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, this.section});
  final SettingsSection? section;
  @override
  Widget build(BuildContext context) {
    final state = MelodyScope.of(context);
    if (section == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('设置')),
        body: ListView(
          padding: EdgeInsets.only(
            bottom: 24 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            SettingsGroup('播放与歌词', [
              _category(context, SettingsSection.playback),
              _category(context, SettingsSection.lyrics),
            ]),
            SettingsGroup('视觉与性能', [
              _category(context, SettingsSection.appearance),
              _category(context, SettingsSection.performance),
            ]),
            SettingsGroup('账号与记录', [
              _category(context, SettingsSection.account),
              _category(context, SettingsSection.records),
            ]),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(section!.title)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          if (section == SettingsSection.account) ...[
            SettingsGroup('账号', [
              SettingsAction(
                icon: Icons.account_circle_rounded,
                title: state.loggedIn ? state.nickname : '网易云音乐登录',
                subtitle: state.loggedIn ? '已连接' : '扫码登录并同步资料',
                onTap: state.loggedIn
                    ? () => _accountSheet(context)
                    : () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const LoginScreen()),
                      ),
              ),
            ]),
            SettingsGroup('音源与服务', [
              SettingsAction(
                icon: Icons.dns_rounded,
                title: '内置网易云服务',
                subtitle: '应用内加密请求 · 无需外部 API',
                onTap: () => _info(
                  context,
                  '内置网易云服务',
                  '搜索、推荐、歌单、歌词和登录请求由应用本地完成，不经过用户配置的中转服务器。',
                ),
              ),
              SettingsAction(
                icon: Icons.hub_rounded,
                title: '授权音源适配器',
                subtitle: state.adapterEndpoint.isEmpty
                    ? '未配置'
                    : state.adapterEndpoint,
                onTap: () => _serviceDialog(context),
              ),
            ]),
          ],
          if (section == SettingsSection.playback) ...[
            RadioGroup<AudioQuality>(
              groupValue: state.quality,
              onChanged: (value) {
                if (value != null && value != state.quality) {
                  state.setQuality(value);
                }
              },
              child: SettingsGroup('默认音质', [
                for (final quality in AudioQuality.values)
                  RadioListTile<AudioQuality>(
                    value: quality,
                    selected: state.quality == quality,
                    title: Text(quality.label),
                    subtitle: Text(switch (quality) {
                      AudioQuality.standard => '128 kbps · 更节省流量',
                      AudioQuality.higher => '192 kbps · 日常聆听',
                      AudioQuality.exhigh => '320 kbps · 更丰富的细节',
                      AudioQuality.lossless => '保留无损细节 · 流量占用较高',
                      AudioQuality.hires => '高解析度音频 · 流量占用较高',
                    }),
                  ),
              ]),
            ),
            const _SettingsNote(
              '选择优先请求的音质；实际可用音质取决于歌曲来源和账号权益。这里不会显示当前歌曲的实际码率。',
            ),
          ],
          if (section == SettingsSection.lyrics) ...[
            SettingsGroup('歌词显示', [
              SettingsSwitch(
                icon: Icons.auto_awesome_rounded,
                title: '逐字歌词',
                subtitle: '随演唱进度逐字高亮',
                value: state.karaokeLyrics,
                onChanged: (v) {
                  state.setSetting('karaokeLyrics', v);
                  state.loadLyrics();
                },
              ),
              SettingsSwitch(
                icon: Icons.translate_rounded,
                title: '显示翻译',
                subtitle: '有翻译时显示第二行',
                value: state.showTranslation,
                onChanged: (v) => state.setSetting('showTranslation', v),
              ),
              SettingsSwitch(
                icon: Icons.subtitles_outlined,
                title: '日语注音',
                subtitle: '在支持的歌词上方显示假名注音',
                value: state.showRuby,
                onChanged: (v) => state.setSetting('showRuby', v),
              ),
              SettingsAction(
                icon: Icons.highlight_rounded,
                title: '歌词高亮风格',
                subtitle: state.lyricHighlightStyle.label,
                onTap: () => _lyricHighlightStyleSheet(context),
              ),
              SettingsAction(
                icon: Icons.sort_rounded,
                title: '歌词来源排序',
                subtitle: state.lyricSourceOrderLabel,
                onTap: () => _lyricSourceOrderSheet(context),
              ),
              SettingsAction(
                icon: Icons.sync_rounded,
                title: '歌词校准',
                subtitle:
                    '${state.lyricDelayMs >= 0 ? '+' : ''}${state.lyricDelayMs} ms · 全局',
                onTap: () => _lyricDelaySheet(context),
              ),
            ]),
            SettingsGroup('动效与模糊', [
              SettingsSwitch(
                icon: Icons.blur_on_rounded,
                title: '歌词页高斯模糊',
                subtitle: '顶部、底部边缘模糊与底栏毛玻璃',
                value: state.lyricBlur,
                onChanged: (v) => state.setSetting('lyricBlur', v),
              ),
              SettingsAction(
                icon: Icons.timer_outlined,
                title: '底栏自动隐藏',
                subtitle: state.lyricDockHideDelaySeconds == 0
                    ? '从不隐藏（常驻）'
                    : '${state.lyricDockHideDelaySeconds} 秒无操作自动隐藏',
                onTap: () => _lyricDockHideDelaySheet(context),
              ),
              SettingsAction(
                icon: Icons.swap_vert_circle_rounded,
                title: '换行弹簧',
                subtitle: '${state.lyricScrollPreset.label} · 仅影响纵向换行',
                onTap: () => _lyricScrollMotionSheet(context),
              ),
              SettingsAction(
                icon: Icons.speed_rounded,
                title: '歌词动画帧率',
                subtitle: '${state.lyricFrameRate} FPS · 仅影响歌词动画',
                onTap: () => _lyricFrameRateSheet(context),
              ),
            ]),
            SettingsGroup('界面动画', [
              SettingsSwitch(
                icon: Icons.animation_rounded,
                title: '界面过渡动画',
                subtitle: '切页滑动、卡片入场与播放页展开动画',
                value: state.uiElementAnimations,
                onChanged: (v) => state.setSetting('uiElementAnimations', v),
              ),
            ]),
          ],
          if (section == SettingsSection.performance) ...[
            SettingsGroup('性能', [
              SettingsSwitch(
                icon: Icons.battery_saver_rounded,
                title: '高效渲染',
                subtitle: '降低波形与动态背景的刷新频率',
                value: state.efficientRendering,
                onChanged: (v) => state.setSetting('efficientRendering', v),
              ),
              SettingsSwitch(
                icon: Icons.energy_savings_leaf_rounded,
                title: '歌词逐字按需挂载',
                subtitle: '仅在当前行与上下相邻行挂载逐字组件，降低歌词页滚动与驻留功耗',
                value: state.lyricLazyKaraokeMount,
                onChanged: (v) => state.setSetting('lyricLazyKaraokeMount', v),
              ),
            ]),
            SettingsGroup('本地存储', const [
              Padding(
                padding: EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('内存与文件缓存'),
                    SizedBox(height: 8),
                    Text('应用会使用运行时内存和本地文件缓存；两者不是同一项容量。'),
                    SizedBox(height: 12),
                    Text('缓存容量查看与清理功能尚未开放。此处仅作说明，不会清除歌曲、账号或播放记录。'),
                  ],
                ),
              ),
            ]),
          ],
          if (section == SettingsSection.appearance) ...[
            SettingsGroup('主题与色彩', [
              SettingsSwitch(
                icon: Icons.palette_rounded,
                title: '封面动态取色',
                subtitle: '播放器与全局主题随当前封面变化',
                value: state.dynamicColor,
                onChanged: (v) => state.setSetting('dynamicColor', v),
              ),
              if (state.dynamicColor)
                SettingsAction(
                  icon: Icons.color_lens_rounded,
                  title: '取色方案',
                  subtitle: state.coverColorStyle.label,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const CoverColorStyleScreen(),
                    ),
                  ),
                ),
            ]),
            SettingsGroup('播放背景', [
              SettingsSwitch(
                icon: Icons.gradient_rounded,
                title: '专辑背景',
                subtitle: '在播放与歌词页显示封面取色背景',
                value: state.gradientPlayerBackground,
                onChanged: (v) =>
                    state.setSetting('gradientPlayerBackground', v),
              ),
              if (state.gradientPlayerBackground)
                SettingsSwitch(
                  icon: Icons.format_color_fill_rounded,
                  title: 'Spotify 式单色渐变',
                  subtitle: '开启：同色系上暗下亮，无持续动画；关闭：动态流光',
                  value: state.singleColorPlayerBackground,
                  onChanged: (v) =>
                      state.setSetting('singleColorPlayerBackground', v),
                ),
            ]),
            SettingsGroup('界面与字重', [
              SettingsSwitch(
                icon: Icons.space_bar_rounded,
                title: '悬浮底栏',
                subtitle: '开启使用悬浮圆角底栏，关闭使用原版贴底导航栏',
                value: state.floatingNavigationBar,
                onChanged: (v) => state.setSetting('floatingNavigationBar', v),
              ),
              SettingsAction(
                icon: Icons.format_bold_rounded,
                title: '全局字重',
                subtitle: state.fontWeightLabel,
                onTap: () => _fontWeightSheet(context),
              ),
            ]),
          ],
          if (section == SettingsSection.records) ...[
            SettingsGroup('聆听记录', [
              SettingsAction(
                icon: Icons.history_rounded,
                title: '最近播放',
                subtitle: '${state.recent.length} 首歌曲',
                onTap: () => _openTrackCollection(
                  context,
                  title: '最近播放',
                  tracks: state.recent,
                  emptyMessage: '还没有播放历史',
                ),
              ),
              SettingsAction(
                icon: Icons.bar_chart_rounded,
                title: '听歌统计',
                subtitle: '本周 ${state.stats.weekLabel}',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const ListeningStatsScreen(),
                  ),
                ),
              ),
            ]),
            SettingsGroup('隐私', [
              SettingsSwitch(
                icon: Icons.visibility_off_rounded,
                title: '私人聆听',
                subtitle: '不计入听歌统计',
                value: state.privateMode,
                onChanged: (v) => state.setSetting('privateMode', v),
              ),
              SettingsAction(
                icon: Icons.privacy_tip_rounded,
                title: '数据与隐私',
                subtitle: '本地数据、Cookie 与授权',
                onTap: () => _info(
                  context,
                  '数据与隐私',
                  '登录 Cookie 仅保存在设备本地，并只发送到你配置的服务地址。',
                ),
              ),
            ]),
            SettingsGroup('关于应用', [
              SettingsAction(
                icon: Icons.code_rounded,
                title: 'GitHub 仓库',
                subtitle: '查看项目主页',
                onTap: () async {
                  try {
                    final opened = await launchUrl(
                      Uri.parse('https://github.com/CLCTY/Sonorynth'),
                      mode: LaunchMode.externalApplication,
                    );
                    if (!opened && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('无法打开 GitHub 仓库')),
                      );
                    }
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('无法打开 GitHub 仓库')),
                      );
                    }
                  }
                },
              ),
              SettingsAction(
                icon: Icons.info_rounded,
                title: '关于 Sonorynth',
                subtitle: '1.12.0 · Flutter / Material 3 Expressive',
                onTap: () => showAboutDialog(
                  context: context,
                  applicationName: 'Sonorynth',
                  applicationVersion: '1.12.0',
                  applicationLegalese: 'Independent implementation.',
                ),
              ),
            ]),
          ],
        ],
      ),
    );
  }
}

Widget _category(BuildContext context, SettingsSection section) {
  final state = MelodyScope.of(context);
  final summary = switch (section) {
    SettingsSection.playback => '默认 ${state.quality.label} · 按歌曲与权益提供',
    SettingsSection.lyrics =>
      '${state.karaokeLyrics ? '逐字开启' : '逐字关闭'} · ${state.lyricBlur ? '模糊开启' : '模糊关闭'} · ${state.lyricScrollPreset.label}',
    SettingsSection.appearance =>
      '深色 · ${state.dynamicColor ? '封面取色' : '固定主题色'}',
    SettingsSection.performance =>
      '高效渲染${state.efficientRendering ? '开启' : '关闭'} · 存储说明',
    SettingsSection.account =>
      state.loggedIn ? '已登录 · ${state.nickname}' : '未登录 · 账号与授权音源',
    SettingsSection.records =>
      '${state.privateMode ? '私人聆听开启' : '私人聆听关闭'} · 记录与隐私',
  };
  return SettingsAction(
    icon: section.icon,
    title: section.title,
    subtitle: summary,
    onTap: () => Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => SettingsScreen(section: section)),
    ),
  );
}

class _SettingsNote extends StatelessWidget {
  const _SettingsNote(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

class CoverColorStyleScreen extends StatelessWidget {
  const CoverColorStyleScreen({super.key});

  static const descriptions = <CoverColorStyle, String>{
    CoverColorStyle.analogous: '锁定封面占比最高的主色，只在相邻色相内延展。与封面联系最稳定，可减少无关颜色。',
    CoverColorStyle.vibrant: '优先封面中的高饱和区域，提高强调色张力与控件对比，适合色彩明快的专辑封面。',
    CoverColorStyle.bright: '保留封面色相并整体抬高明度，界面更通透柔和，适合白天与浅色模式。',
    CoverColorStyle.balanced: '综合颜色占比、饱和度和明度，保留主色也适度引入辅助色，适合大多数封面。',
    CoverColorStyle.diverse: '从封面中选择色相差异明显的颜色，让不同控件分层更丰富，适合多色插画封面。',
  };

  static const previews = <CoverColorStyle, List<Color>>{
    CoverColorStyle.analogous: [
      Color(0xff7267a8),
      Color(0xff8b78b0),
      Color(0xffa58db8),
      Color(0xffd5cce3),
    ],
    CoverColorStyle.vibrant: [
      Color(0xff6750d8),
      Color(0xffd63a72),
      Color(0xffff8a2a),
      Color(0xff25a9a0),
    ],
    CoverColorStyle.bright: [
      Color(0xff9e9be8),
      Color(0xfff1a9ca),
      Color(0xffffd39b),
      Color(0xffb7dfd8),
    ],
    CoverColorStyle.balanced: [
      Color(0xff6f72a7),
      Color(0xffa06f8e),
      Color(0xffbf8b62),
      Color(0xffd7d1df),
    ],
    CoverColorStyle.diverse: [
      Color(0xff6256a8),
      Color(0xffc85a78),
      Color(0xffd5a13c),
      Color(0xff3e9b8a),
    ],
  };

  @override
  Widget build(BuildContext context) {
    final state = MelodyScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('取色方案')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 20),
            child: Text(
              '颜色仍来自当前封面，方案只决定优先保留哪些颜色以及如何调整明度与饱和度。',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ),
          for (final style in CoverColorStyle.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _ColorStyleCard(
                style: style,
                description: descriptions[style]!,
                colors: previews[style]!,
                selected: state.coverColorStyle == style,
                onTap: () => state.setCoverColorStyle(style),
              ),
            ),
        ],
      ),
    );
  }
}

class _ColorStyleCard extends StatefulWidget {
  const _ColorStyleCard({
    required this.style,
    required this.description,
    required this.colors,
    required this.selected,
    required this.onTap,
  });
  final CoverColorStyle style;
  final String description;
  final List<Color> colors;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_ColorStyleCard> createState() => _ColorStyleCardState();
}

class _ColorStyleCardState extends State<_ColorStyleCard> {
  bool pressed = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = pressed
        ? 14.0
        : widget.selected
        ? 22.0
        : 32.0;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutBack,
      decoration: BoxDecoration(
        color: widget.selected
            ? scheme.primaryContainer
            : scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: widget.selected ? scheme.primary : Colors.transparent,
          width: 2,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: widget.onTap,
          onTapDown: (_) => setState(() => pressed = true),
          onTapUp: (_) => setState(() => pressed = false),
          onTapCancel: () => setState(() => pressed = false),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _PaletteDots(colors: widget.colors),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              widget.style.label,
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(
                                    fontWeight: MelodyScope.of(
                                      context,
                                    ).emphasisWeight,
                                  ),
                            ),
                          ),
                          Icon(
                            Icons.check_circle_rounded,
                            color: scheme.primary,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        widget.description,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PaletteDots extends StatelessWidget {
  const _PaletteDots({required this.colors});
  final List<Color> colors;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 76,
    height: 78,
    child: Stack(
      children: [
        _dot(context, 0, 4, 4, 48),
        _dot(context, 1, 34, 2, 36),
        _dot(context, 2, 30, 34, 42),
        _dot(context, 3, 4, 48, 28),
      ],
    ),
  );

  Widget _dot(
    BuildContext context,
    int index,
    double left,
    double top,
    double size,
  ) => Positioned(
    left: left,
    top: top,
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: colors[index],
        shape: BoxShape.circle,
        border: Border.all(
          color: Theme.of(context).colorScheme.surface,
          width: 3,
        ),
      ),
    ),
  );
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final countryController = TextEditingController(text: '86');
  final phoneController = TextEditingController();
  final captchaController = TextEditingController();
  String? qrUrl;
  String? key;
  String status = '准备二维码';
  bool busy = false;
  bool phoneMode = false;
  int captchaSeconds = 0;
  Timer? timer;
  Timer? captchaTimer;

  @override
  void dispose() {
    timer?.cancel();
    captchaTimer?.cancel();
    countryController.dispose();
    phoneController.dispose();
    captchaController.dispose();
    super.dispose();
  }

  void selectMode(bool value) {
    timer?.cancel();
    setState(() {
      phoneMode = value;
      busy = false;
      status = value ? '使用网易云绑定手机号登录' : '准备二维码';
    });
  }

  Future<void> create() async {
    final state = MelodyScope.of(context);
    setState(() {
      busy = true;
      status = '正在获取二维码…';
    });
    try {
      final session = await state.api.createQrLogin();
      if (!mounted) return;
      setState(() {
        qrUrl = session.url;
        key = session.key;
        busy = false;
        status = '请用网易云音乐扫码';
      });
      timer?.cancel();
      timer = Timer.periodic(const Duration(seconds: 2), (_) => check());
    } catch (error) {
      if (mounted) {
        setState(() {
          busy = false;
          status = '获取失败：$error';
        });
      }
    }
  }

  Future<void> check() async {
    if (key == null) return;
    final state = MelodyScope.of(context);
    try {
      final result = await state.api.checkQr(key!);
      if (!mounted) return;
      setState(
        () => status = result.message.isEmpty
            ? '状态 ${result.code}'
            : result.message,
      );
      if (result.code == 803) {
        timer?.cancel();
        await state.finishLogin(result.cookie ?? '');
        if (mounted) Navigator.pop(context);
      } else if (result.code == 800) {
        timer?.cancel();
        setState(() => status = '二维码已过期，请刷新');
      }
    } catch (_) {}
  }

  Future<void> sendCaptcha() async {
    final phone = phoneController.text.trim();
    final countryCode = countryController.text.trim();
    if (!RegExp(r'^\d{5,15}$').hasMatch(phone) ||
        !RegExp(r'^\d{1,4}$').hasMatch(countryCode)) {
      setState(() => status = '请检查国家区号和手机号');
      return;
    }
    setState(() {
      busy = true;
      status = '正在发送短信验证码…';
    });
    try {
      await MelodyScope.of(
        context,
      ).api.sendPhoneCaptcha(phone, countryCode: countryCode);
      if (!mounted) return;
      captchaTimer?.cancel();
      setState(() {
        busy = false;
        captchaSeconds = 60;
        status = '验证码已发送';
      });
      captchaTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) return;
        setState(() => captchaSeconds--);
        if (captchaSeconds <= 0) timer.cancel();
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          busy = false;
          status = '发送失败：$error';
        });
      }
    }
  }

  Future<void> phoneLogin() async {
    final phone = phoneController.text.trim();
    final captcha = captchaController.text.trim();
    final countryCode = countryController.text.trim();
    if (!RegExp(r'^\d{5,15}$').hasMatch(phone) ||
        !RegExp(r'^\d{4,8}$').hasMatch(captcha)) {
      setState(() => status = '请填写有效的手机号和验证码');
      return;
    }
    setState(() {
      busy = true;
      status = '正在登录…';
    });
    try {
      final state = MelodyScope.of(context);
      await state.api.loginWithPhoneCaptcha(
        phone,
        captcha,
        countryCode: countryCode,
      );
      await state.finishLogin('');
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() {
          busy = false;
          status = '登录失败：$error';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('登录网易云音乐')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(
            children: [
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: false,
                    icon: Icon(Icons.qr_code_2_rounded),
                    label: Text('扫码'),
                  ),
                  ButtonSegment(
                    value: true,
                    icon: Icon(Icons.phone_android_rounded),
                    label: Text('手机号'),
                  ),
                ],
                selected: {phoneMode},
                onSelectionChanged: (value) => selectMode(value.first),
              ),
              const SizedBox(height: 30),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 360),
                switchInCurve: const Cubic(.05, .7, .1, 1),
                switchOutCurve: const Cubic(.3, 0, .8, .15),
                child: phoneMode ? _phoneLoginForm() : _qrLoginPanel(context),
              ),
              const SizedBox(height: 24),
              Text(
                status,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: MelodyScope.of(context).emphasisWeight,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                '登录凭据使用 Android 加密存储，仅由应用内网易云请求引擎读取。',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _qrLoginPanel(BuildContext context) => Column(
    key: const ValueKey('qr-login'),
    children: [
      Container(
        width: 260,
        height: 260,
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(36),
        ),
        child: qrUrl == null
            ? Icon(
                Icons.qr_code_2_rounded,
                size: 130,
                color: Theme.of(context).colorScheme.primary,
              )
            : QrImageView(data: qrUrl!, size: 220),
      ),
      const SizedBox(height: 24),
      FilledButton.icon(
        onPressed: busy ? null : create,
        icon: busy
            ? const SizedBox.square(
                dimension: 18,
                child: MorphingLoadingIndicator(size: 18),
              )
            : const Icon(Icons.refresh_rounded),
        label: Text(qrUrl == null ? '生成二维码' : '刷新二维码'),
      ),
    ],
  );

  Widget _phoneLoginForm() => ConstrainedBox(
    key: const ValueKey('phone-login'),
    constraints: const BoxConstraints(maxWidth: 420),
    child: Column(
      children: [
        Row(
          children: [
            SizedBox(
              width: 94,
              child: TextField(
                controller: countryController,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: '区号',
                  prefixText: '+',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: phoneController,
                keyboardType: TextInputType.phone,
                autofillHints: const [AutofillHints.telephoneNumber],
                decoration: const InputDecoration(
                  labelText: '手机号',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        TextField(
          controller: captchaController,
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
          decoration: InputDecoration(
            labelText: '短信验证码',
            border: const OutlineInputBorder(),
            suffixIcon: TextButton(
              onPressed: busy || captchaSeconds > 0 ? null : sendCaptcha,
              child: Text(captchaSeconds > 0 ? '${captchaSeconds}s' : '获取验证码'),
            ),
          ),
          onSubmitted: (_) => busy ? null : phoneLogin(),
        ),
        const SizedBox(height: 22),
        FilledButton.icon(
          onPressed: busy ? null : phoneLogin,
          icon: busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: MorphingLoadingIndicator(size: 18),
                )
              : const Icon(Icons.login_rounded),
          label: const Text('登录'),
        ),
      ],
    ),
  );
}

class PlaylistScreen extends StatefulWidget {
  const PlaylistScreen({super.key, required this.playlist});
  final MusicPlaylist playlist;

  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  Future<MusicPlaylist>? detail;
  MusicPlaylist? latest;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    detail ??= MelodyScope.of(context).loadPlaylist(widget.playlist);
  }

  @override
  Widget build(BuildContext context) {
    final state = MelodyScope.of(context);
    return FutureBuilder<MusicPlaylist>(
      future: detail,
      builder: (context, snapshot) {
        if (snapshot.hasData) latest = snapshot.data;
        final playlist = snapshot.data ?? latest ?? widget.playlist;
        final size = MediaQuery.sizeOf(context);
        final isLandscape =
            size.width >= 640 && size.width > size.height * 1.15;
        final systemBottom = MediaQuery.paddingOf(context).bottom;
        final actions = <Widget>[
          if (state.cloudPlaylists.any((item) => item.id == playlist.id))
            IconButton(
              tooltip: '一键导入本地歌单',
              onPressed: () async {
                final imported = await state.importPlaylistToLocal(playlist);
                if (!context.mounted || imported == null) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('已导入“${imported.name}”')),
                );
              },
              icon: const Icon(Icons.download_done_rounded),
            ),
          IconButton(
            onPressed: () => setState(() {
              detail = state.loadPlaylist(
                latest ?? widget.playlist,
                forceRefresh: true,
              );
            }),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ];
        final descriptionText = playlist.description.isEmpty
            ? playlist.id.startsWith('local-')
                  ? '本地歌单'
                  : '网易云音乐歌单'
            : playlist.description;

        return Scaffold(
          extendBody: false,
          body: Stack(
            children: [
              Positioned.fill(
                bottom: 0,
                child: isLandscape
                    ? SafeArea(
                        bottom: false,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              width: (size.width * 0.36).clamp(240.0, 340.0),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  8,
                                  12,
                                  16,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        const BackButton(),
                                        const Spacer(),
                                        ...actions,
                                      ],
                                    ),
                                    Expanded(
                                      child: SingleChildScrollView(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Center(
                                              child: PlaylistCover(
                                                playlist: playlist,
                                                size: (size.height * 0.36)
                                                    .clamp(96.0, 160.0),
                                              ),
                                            ),
                                            const SizedBox(height: 14),
                                            Text(
                                              playlist.name,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleLarge
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              descriptionText,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodyMedium
                                                  ?.copyWith(
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .onSurfaceVariant,
                                                  ),
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              '${playlist.displayTrackCount} 首歌曲',
                                              style: Theme.of(
                                                context,
                                              ).textTheme.labelLarge,
                                            ),
                                            const SizedBox(height: 12),
                                            SizedBox(
                                              width: double.infinity,
                                              child: FilledButton.icon(
                                                onPressed:
                                                    playlist.tracks.isEmpty
                                                    ? null
                                                    : () => state.playTrack(
                                                        playlist.tracks.first,
                                                        from: playlist.tracks,
                                                      ),
                                                icon: const Icon(
                                                  Icons.play_arrow_rounded,
                                                ),
                                                label: const Text('播放全部'),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const VerticalDivider(width: 1),
                            Expanded(
                              child: CustomScrollView(
                                slivers: [
                                  if (snapshot.connectionState ==
                                      ConnectionState.waiting)
                                    const SliverToBoxAdapter(
                                      child: Padding(
                                        padding: EdgeInsets.all(24),
                                        child: Center(
                                          child: MorphingLoadingIndicator(),
                                        ),
                                      ),
                                    ),
                                  if (snapshot.hasError)
                                    SliverFillRemaining(
                                      child: Center(
                                        child: Text('加载失败：${snapshot.error}'),
                                      ),
                                    )
                                  else if (playlist.tracks.isEmpty &&
                                      snapshot.connectionState !=
                                          ConnectionState.waiting)
                                    const SliverFillRemaining(
                                      child: Center(child: Text('歌单还是空的')),
                                    )
                                  else
                                    TrackSliver(tracks: playlist.tracks),
                                  SliverToBoxAdapter(
                                    child: SizedBox(
                                      height: state.hasCurrent
                                          ? 108 + systemBottom
                                          : 24 + systemBottom,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      )
                    : CustomScrollView(
                        slivers: [
                          SliverAppBar.large(
                            title: Text(playlist.name),
                            actions: actions,
                          ),
                          if (snapshot.connectionState ==
                              ConnectionState.waiting)
                            const SliverToBoxAdapter(
                              child: Padding(
                                padding: EdgeInsets.all(24),
                                child: Center(
                                  child: MorphingLoadingIndicator(),
                                ),
                              ),
                            ),
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
                              child: Row(
                                children: [
                                  PlaylistCover(playlist: playlist, size: 110),
                                  const SizedBox(width: 18),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          descriptionText,
                                          maxLines: 3,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(
                                            context,
                                          ).textTheme.bodyLarge,
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          '${playlist.displayTrackCount} 首歌曲',
                                        ),
                                        const SizedBox(height: 14),
                                        FilledButton.icon(
                                          onPressed: playlist.tracks.isEmpty
                                              ? null
                                              : () => state.playTrack(
                                                  playlist.tracks.first,
                                                  from: playlist.tracks,
                                                ),
                                          icon: const Icon(
                                            Icons.play_arrow_rounded,
                                          ),
                                          label: const Text('播放'),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (snapshot.hasError)
                            SliverFillRemaining(
                              child: Center(
                                child: Text('加载失败：${snapshot.error}'),
                              ),
                            )
                          else if (playlist.tracks.isEmpty &&
                              snapshot.connectionState !=
                                  ConnectionState.waiting)
                            const SliverFillRemaining(
                              child: Center(child: Text('歌单还是空的')),
                            )
                          else
                            TrackSliver(tracks: playlist.tracks),
                          SliverToBoxAdapter(
                            child: SizedBox(
                              height: state.hasCurrent
                                  ? 108 + systemBottom
                                  : 24 + systemBottom,
                            ),
                          ),
                        ],
                      ),
              ),
              if (state.hasCurrent)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 12 + systemBottom,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: isLandscape ? 640 : double.infinity,
                      ),
                      child: MiniPlayerHero(state: state),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.action, this.onTap});
  final String title;
  final String? action;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 12, 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontSize: 21,
              fontWeight: FontWeight.w700,
              letterSpacing: -.2,
            ),
          ),
        ),
        if (action != null)
          if (onTap != null)
            TextButton(onPressed: onTap, child: Text(action!))
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              child: Text(
                action!,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
      ],
    ),
  );
}

/// Keeps expressive cards compact on phones, tablets and landscape windows.
/// The cards gain columns instead of stretching vertically with the viewport.
class AdaptiveM3Grid extends StatelessWidget {
  const AdaptiveM3Grid({
    super.key,
    required this.children,
    required this.preferredHeight,
    this.minCardWidth = 210,
  });

  final List<Widget> children;
  final double preferredHeight;
  final double minCardWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final available = constraints.maxWidth - 32;
      final columns = math
          .max(2, math.min(4, ((available + 10) / (minCardWidth + 10)).floor()))
          .clamp(1, children.length)
          .toInt();
      final cardWidth = (available - (columns - 1) * 10) / columns;
      // Accommodate accessibility text scaling without shrinking labels.
      final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final cardHeight = preferredHeight + math.max(0, textScale - 1) * 64;
      return GridView.count(
        crossAxisCount: columns,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: cardWidth / cardHeight,
        children: [
          for (var index = 0; index < children.length; index++)
            MotionEntrance(
              order: index,
              child: MotionPress(child: children[index]),
            ),
        ],
      );
    },
  );
}

List<Track> _knownLikedTracks(MelodyState state) {
  final byId = <String, Track>{};
  for (final track in <Track>[
    ...state.recent,
    ...state.queue,
    ...state.recommendations,
    ...state.cloudHistory,
    for (final playlist in state.allPlaylists) ...playlist.tracks,
  ]) {
    if (state.likedTrackIds.contains(track.id)) byId[track.id] = track;
  }
  return byId.values.toList();
}

void _openTrackCollection(
  BuildContext context, {
  required String title,
  required List<Track> tracks,
  required String emptyMessage,
}) => Navigator.push(
  context,
  MaterialPageRoute(
    builder: (_) => TrackCollectionScreen(
      title: title,
      tracks: tracks,
      emptyMessage: emptyMessage,
    ),
  ),
);

class TrackCollectionScreen extends StatelessWidget {
  const TrackCollectionScreen({
    super.key,
    required this.title,
    required this.tracks,
    required this.emptyMessage,
  });

  final String title;
  final List<Track> tracks;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    final state = MelodyScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton.filledTonal(
            tooltip: '播放全部',
            onPressed: tracks.isEmpty
                ? null
                : () => state.playTrack(tracks.first, from: tracks),
            icon: const Icon(Icons.play_arrow_rounded),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: tracks.isEmpty
          ? Center(child: Text(emptyMessage))
          : CustomScrollView(slivers: [TrackSliver(tracks: tracks)]),
    );
  }
}

class PlaylistCollectionScreen extends StatelessWidget {
  const PlaylistCollectionScreen({
    super.key,
    required this.playlists,
    this.title = '歌单合集',
  });
  final List<MusicPlaylist> playlists;
  final String title;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: playlists.isEmpty
        ? const Center(child: Text('暂无歌单'))
        : ListView.builder(
            itemCount: playlists.length,
            itemBuilder: (context, index) {
              final playlist = playlists[index];
              return PlaylistTile(
                playlist: playlist,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PlaylistScreen(playlist: playlist),
                  ),
                ),
              );
            },
          ),
  );
}

class ListeningStatsScreen extends StatelessWidget {
  const ListeningStatsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = MelodyScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final week = state.stats.currentWeek;
    final maxSeconds = week.fold<int>(
      1,
      (current, day) => math.max(current, day.seconds),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('听歌统计')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          AdaptiveM3Grid(
            preferredHeight: 132,
            minCardWidth: 180,
            children: [
              StatTile(
                icon: Icons.today_rounded,
                value: state.stats.todayLabel,
                label: '今日聆听',
                shape: M3ContentShape.softSquare,
                valueFontSize: 24,
              ),
              StatTile(
                icon: Icons.calendar_view_week_rounded,
                value: state.stats.weekLabel,
                label: '本周聆听',
                tone: 1,
                shape: M3ContentShape.softSquare,
                valueFontSize: 24,
              ),
              StatTile(
                icon: Icons.play_circle_rounded,
                value: '${state.stats.totalPlays}',
                label: '累计播放',
                tone: 2,
                shape: M3ContentShape.softSquare,
                valueFontSize: 24,
              ),
              StatTile(
                icon: Icons.local_fire_department_rounded,
                value: '${state.stats.streakDays} 天',
                label: '连续聆听',
                shape: M3ContentShape.softSquare,
                valueFontSize: 24,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Card(
            color: scheme.surfaceContainerHigh,
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(32),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '本周趋势',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: state.emphasisWeight,
                    ),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    height:
                        180 +
                        math.max(
                              0,
                              MediaQuery.textScalerOf(context).scale(14) / 14 -
                                  1,
                            ) *
                            100,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (final day in week)
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Text(
                                  _compactListeningTime(day.seconds),
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                                const SizedBox(height: 7),
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 420),
                                  curve: Curves.easeOutCubic,
                                  width: 22,
                                  height: 12 + 112 * day.seconds / maxSeconds,
                                  decoration: BoxDecoration(
                                    color: day.isToday
                                        ? scheme.primary
                                        : scheme.secondary,
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(day.label),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _compactListeningTime(int seconds) {
  if (seconds < 60) return '$seconds秒';
  final minutes = seconds ~/ 60;
  return minutes < 60 ? '$minutes分' : '${minutes ~/ 60}时';
}

class Cover extends StatelessWidget {
  const Cover({
    super.key,
    required this.track,
    required this.size,
    required this.radius,
  });
  final Track track;
  final double size;
  final double radius;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: Color(track.seedColor).withValues(alpha: .2),
      borderRadius: BorderRadius.circular(radius),
    ),
    clipBehavior: Clip.antiAlias,
    child: track.coverUrl.isEmpty
        ? Icon(Icons.music_note_rounded, size: size * .42)
        : ArtworkImage(
            url: track.coverUrl,
            size: (size * 2).round(),
            fit: BoxFit.cover,
            fallback: Icon(Icons.album_rounded, size: size * .48),
          ),
  );
}

class PlaylistCover extends StatelessWidget {
  const PlaylistCover({super.key, required this.playlist, required this.size});
  final MusicPlaylist playlist;
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .24),
    child: SizedBox.square(
      dimension: size,
      child: playlist.coverUrl.isEmpty
          ? ColoredBox(
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: const Icon(Icons.queue_music_rounded),
            )
          : ArtworkImage(
              url: playlist.coverUrl,
              size: (size * 2).round(),
              fit: BoxFit.cover,
              fallback: ColoredBox(
                color: Theme.of(context).colorScheme.secondaryContainer,
                child: const Icon(Icons.queue_music_rounded),
              ),
            ),
    ),
  );
}

class HorizontalTracks extends StatelessWidget {
  const HorizontalTracks({
    super.key,
    required this.tracks,
    this.shapeId,
    this.shapeTitle = '歌曲卡片整组形状',
  });
  final List<Track> tracks;
  final String? shapeId;
  final String shapeTitle;
  @override
  Widget build(BuildContext context) {
    final state = MelodyScope.of(context);
    final shape =
        M3ContentShape.values[state.cardShape(shapeId ?? 'track_cards', 0)];
    final border = _m3ContentBorder(shape);
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: tracks.length,
      separatorBuilder: (_, _) => const SizedBox(width: 12),
      itemBuilder: (context, i) {
        final track = tracks[i];
        final card = MotionPress(
          child: SizedBox(
            width: 138,
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: () => state.playTrack(track, from: tracks),
              onLongPress: shapeId == null
                  ? null
                  : () => _editCardShape(
                      context,
                      state,
                      shapeId!,
                      title: shapeTitle,
                    ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Material(
                    shape: border,
                    clipBehavior: Clip.antiAlias,
                    child: Cover(track: track, size: 138, radius: 0),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: MelodyScope.of(context).emphasisWeight,
                    ),
                  ),
                  Text(
                    track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        );
        return i < 5 ? MotionEntrance(order: i, child: card) : card;
      },
    );
  }
}

class HorizontalPlaylists extends StatelessWidget {
  const HorizontalPlaylists({
    super.key,
    required this.playlists,
    this.shapeId,
    this.shapeTitle = '歌单卡片整组形状',
  });
  final List<MusicPlaylist> playlists;
  final String? shapeId;
  final String shapeTitle;

  @override
  Widget build(BuildContext context) {
    final state = MelodyScope.of(context);
    final shape =
        M3ContentShape.values[state.cardShape(shapeId ?? 'playlist_cards', 4)];
    final border = _m3ContentBorder(shape);
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: playlists.length,
      separatorBuilder: (_, _) => const SizedBox(width: 12),
      itemBuilder: (context, index) {
        final playlist = playlists[index];
        final card = MotionPress(
          child: SizedBox(
            width: 138,
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => PlaylistScreen(playlist: playlist),
                ),
              ),
              onLongPress: shapeId == null
                  ? null
                  : () => _editCardShape(
                      context,
                      state,
                      shapeId!,
                      title: shapeTitle,
                    ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox.square(
                    dimension: 138,
                    child: Material(
                      shape: border,
                      clipBehavior: Clip.antiAlias,
                      child: playlist.coverUrl.isEmpty
                          ? ColoredBox(
                              color: Theme.of(
                                context,
                              ).colorScheme.secondaryContainer,
                              child: const Icon(Icons.queue_music_rounded),
                            )
                          : ArtworkImage(
                              url: playlist.coverUrl,
                              size: 300,
                              fit: BoxFit.cover,
                              fallback: ColoredBox(
                                color: Theme.of(
                                  context,
                                ).colorScheme.secondaryContainer,
                                child: const Icon(Icons.queue_music_rounded),
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    playlist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: MelodyScope.of(context).emphasisWeight,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        return index < 5 ? MotionEntrance(order: index, child: card) : card;
      },
    );
  }
}

class TrackSliver extends StatelessWidget {
  const TrackSliver({super.key, required this.tracks, this.showSource = false});
  final List<Track> tracks;
  final bool showSource;
  @override
  Widget build(BuildContext context) {
    final state = MelodyScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    return SliverList.builder(
      itemCount: tracks.length,
      itemBuilder: (context, i) {
        final track = tracks[i];
        final isCurrent = state.hasCurrent && track.id == state.current.id;
        final Widget tile = MotionPress(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: isCurrent
                    ? scheme.secondaryContainer.withValues(alpha: .5)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(20),
              ),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 2,
                ),
                leading: Cover(track: track, size: 54, radius: 16),
                title: Row(
                  children: [
                    if (isCurrent) ...[
                      Icon(
                        state.playing
                            ? Icons.graphic_eq_rounded
                            : Icons.pause_circle_outline_rounded,
                        size: 18,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isCurrent ? scheme.primary : null,
                          fontWeight: state.emphasisWeight,
                        ),
                      ),
                    ),
                  ],
                ),
                subtitle: Text(
                  [
                    track.artist,
                    if (track.album.isNotEmpty) track.album,
                    if (showSource) track.sourceLabel,
                  ].where((value) => value.isNotEmpty).join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  onPressed: () => _trackActions(context, track),
                  icon: const Icon(Icons.more_vert_rounded),
                ),
                onTap: () => state.playTrack(track, from: tracks),
              ),
            ),
          ),
        );
        return i < 6 ? MotionEntrance(order: i, child: tile) : tile;
      },
    );
  }
}

class PlaylistTile extends StatelessWidget {
  const PlaylistTile({super.key, required this.playlist, this.onTap});
  final MusicPlaylist playlist;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => MotionPress(
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
      leading: SizedBox.square(
        dimension: 68,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: playlist.coverUrl.isEmpty
              ? ColoredBox(
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  child: const Icon(Icons.queue_music_rounded),
                )
              : ArtworkImage(
                  url: playlist.coverUrl,
                  size: 160,
                  fit: BoxFit.cover,
                  fallback: ColoredBox(
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    child: const Icon(Icons.queue_music_rounded),
                  ),
                ),
        ),
      ),
      title: Text(
        playlist.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontWeight: MelodyScope.of(context).emphasisWeight),
      ),
      subtitle: Text(
        '${playlist.displayTrackCount} 首歌曲 · '
        '${playlist.id.startsWith('local-') ? '本地' : '网易云'}',
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    ),
  );
}

enum M3ContentShape {
  square,
  slanted,
  gem,
  pill,
  softSquare,
  oval,
  diamond,
  hexagon,
  pentagon,
  cookie4,
  cookie6,
  clover,
  burst,
  flower,
}

ShapeBorder _m3ContentBorder(M3ContentShape shape) => switch (shape) {
  M3ContentShape.square => RoundedSuperellipseBorder(
    borderRadius: BorderRadius.circular(24),
  ),
  M3ContentShape.softSquare => RoundedSuperellipseBorder(
    borderRadius: BorderRadius.circular(40),
  ),
  M3ContentShape.pill => const StadiumBorder(),
  M3ContentShape.oval => const OvalBorder(),
  _ => M3PolygonBorder(shape),
};

EdgeInsets _m3ShapeSafePadding(M3ContentShape shape, {double vertical = 16}) =>
    switch (shape) {
      M3ContentShape.gem || M3ContentShape.diamond => EdgeInsets.symmetric(
        horizontal: 32,
        vertical: vertical + 5,
      ),
      M3ContentShape.slanted || M3ContentShape.pentagon => EdgeInsets.symmetric(
        horizontal: 27,
        vertical: vertical + 2,
      ),
      M3ContentShape.cookie4 ||
      M3ContentShape.cookie6 ||
      M3ContentShape.clover ||
      M3ContentShape.burst ||
      M3ContentShape.flower => EdgeInsets.symmetric(
        horizontal: 25,
        vertical: vertical + 3,
      ),
      M3ContentShape.pill || M3ContentShape.oval => EdgeInsets.symmetric(
        horizontal: 23,
        vertical: vertical,
      ),
      _ => EdgeInsets.symmetric(horizontal: 18, vertical: vertical),
    };

Future<void> _editCardShape(
  BuildContext context,
  MelodyState state,
  String cardId, {
  String title = '编辑卡片形状',
  List<String> groupIds = const [],
  String groupLabel = '整组',
}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (sheetContext) {
    const labels = [
      '柔方',
      '斜切',
      '宝石',
      '胶囊',
      '超柔方',
      '椭圆',
      '菱形',
      '六边形',
      '五边形',
      '四瓣曲奇',
      '六瓣曲奇',
      '四叶草',
      '星芒',
      '花冠',
    ];
    const icons = [
      Icons.crop_square_rounded,
      Icons.change_history_rounded,
      Icons.hexagon_outlined,
      Icons.toggle_on_outlined,
      Icons.rounded_corner_rounded,
      Icons.circle_outlined,
      Icons.diamond_outlined,
      Icons.hexagon_rounded,
      Icons.pentagon_outlined,
      Icons.cookie_outlined,
      Icons.cookie_rounded,
      Icons.filter_vintage_rounded,
      Icons.flare_rounded,
      Icons.local_florist_rounded,
    ];
    var applyToGroup = groupIds.isNotEmpty;
    return StatefulBuilder(
      builder: (context, setSheetState) => SizedBox(
        height: MediaQuery.sizeOf(context).height * .78,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(sheetContext).textTheme.headlineSmall?.copyWith(
                  fontWeight: MelodyScope.of(sheetContext).emphasisWeight,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '选择 Material 3 Expressive 形状，内容会自动避开切角与收窄区域。',
                style: Theme.of(sheetContext).textTheme.bodyMedium,
              ),
              if (groupIds.isNotEmpty) ...[
                const SizedBox(height: 14),
                SegmentedButton<bool>(
                  segments: [
                    const ButtonSegment(value: false, label: Text('当前卡片')),
                    ButtonSegment(value: true, label: Text(groupLabel)),
                  ],
                  selected: {applyToGroup},
                  onSelectionChanged: (selection) =>
                      setSheetState(() => applyToGroup = selection.first),
                ),
              ],
              const SizedBox(height: 16),
              Expanded(
                child: GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 1.7,
                  ),
                  itemCount: M3ContentShape.values.length,
                  itemBuilder: (context, index) {
                    final shape = M3ContentShape.values[index];
                    final isSelected = state.cardShape(cardId, 0) == index;
                    final border = _m3ContentBorder(shape);
                    return AnimatedScale(
                      scale: isSelected ? 1 : .96,
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeOutBack,
                      child: Material(
                        color: isSelected
                            ? Theme.of(context).colorScheme.primaryContainer
                            : Theme.of(
                                context,
                              ).colorScheme.surfaceContainerHigh,
                        shape: border,
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          customBorder: border,
                          onTap: () {
                            state.setCardShapes(
                              applyToGroup ? groupIds : [cardId],
                              index,
                            );
                            Navigator.pop(sheetContext);
                          },
                          child: Padding(
                            padding: _m3ShapeSafePadding(shape, vertical: 10),
                            child: Row(
                              children: [
                                Icon(icons[index], size: 21),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    labels[index],
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.labelLarge,
                                  ),
                                ),
                                if (isSelected)
                                  const Icon(
                                    Icons.check_circle_rounded,
                                    size: 19,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  },
);

class M3PolygonBorder extends ShapeBorder {
  const M3PolygonBorder(this.shape);
  final M3ContentShape shape;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect.deflate(1), textDirection: textDirection);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final points = switch (shape) {
      M3ContentShape.slanted => <Offset>[
        Offset(rect.left + rect.height * .20, rect.top),
        Offset(rect.right, rect.top),
        Offset(rect.right - rect.height * .20, rect.bottom),
        Offset(rect.left, rect.bottom),
      ],
      M3ContentShape.gem => <Offset>[
        Offset(rect.left + rect.width * .28, rect.top),
        Offset(rect.right - rect.width * .18, rect.top),
        Offset(rect.right, rect.top + rect.height * .42),
        Offset(rect.right - rect.width * .28, rect.bottom),
        Offset(rect.left + rect.width * .18, rect.bottom),
        Offset(rect.left, rect.top + rect.height * .58),
      ],
      M3ContentShape.diamond => <Offset>[
        Offset(rect.center.dx, rect.top),
        Offset(rect.right, rect.center.dy),
        Offset(rect.center.dx, rect.bottom),
        Offset(rect.left, rect.center.dy),
      ],
      M3ContentShape.hexagon => <Offset>[
        Offset(rect.left + rect.width * .24, rect.top),
        Offset(rect.right - rect.width * .24, rect.top),
        Offset(rect.right, rect.center.dy),
        Offset(rect.right - rect.width * .24, rect.bottom),
        Offset(rect.left + rect.width * .24, rect.bottom),
        Offset(rect.left, rect.center.dy),
      ],
      M3ContentShape.pentagon => _radialPoints(rect, 5),
      M3ContentShape.cookie4 => _radialPoints(rect, 8, alternatingRadius: .82),
      M3ContentShape.cookie6 => _radialPoints(rect, 12, alternatingRadius: .84),
      M3ContentShape.clover => _radialPoints(rect, 8, alternatingRadius: .58),
      M3ContentShape.burst => _radialPoints(rect, 24, alternatingRadius: .70),
      M3ContentShape.flower => _radialPoints(rect, 16, alternatingRadius: .83),
      _ => <Offset>[
        rect.topLeft,
        rect.topRight,
        rect.bottomRight,
        rect.bottomLeft,
      ],
    };
    final radius = switch (shape) {
      M3ContentShape.burst => 5.0,
      M3ContentShape.cookie6 || M3ContentShape.flower => 8.0,
      M3ContentShape.cookie4 || M3ContentShape.clover => 10.0,
      M3ContentShape.gem => 15.0,
      _ => 18.0,
    };
    return _roundedPolygon(points, radius);
  }

  List<Offset> _radialPoints(
    Rect rect,
    int count, {
    double alternatingRadius = 1,
  }) {
    final radiusX = rect.width / 2;
    final radiusY = rect.height / 2;
    return List<Offset>.generate(count, (index) {
      final scale = index.isEven ? 1.0 : alternatingRadius;
      final angle = -math.pi / 2 + math.pi * 2 * index / count;
      return Offset(
        rect.center.dx + math.cos(angle) * radiusX * scale,
        rect.center.dy + math.sin(angle) * radiusY * scale,
      );
    });
  }

  Path _roundedPolygon(List<Offset> points, double radius) {
    final incoming = <Offset>[];
    final outgoing = <Offset>[];
    for (var i = 0; i < points.length; i++) {
      final previous = points[(i - 1 + points.length) % points.length];
      final current = points[i];
      final next = points[(i + 1) % points.length];
      final inLength = (current - previous).distance;
      final outLength = (next - current).distance;
      final cut = math.min(radius, math.min(inLength, outLength) * .28);
      incoming.add(current + (previous - current) / inLength * cut);
      outgoing.add(current + (next - current) / outLength * cut);
    }
    final path = Path()..moveTo(outgoing.first.dx, outgoing.first.dy);
    for (var i = 1; i <= points.length; i++) {
      final index = i % points.length;
      path
        ..lineTo(incoming[index].dx, incoming[index].dy)
        ..quadraticBezierTo(
          points[index].dx,
          points[index].dy,
          outgoing[index].dx,
          outgoing[index].dy,
        );
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => this;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is M3PolygonBorder && other.shape == shape);

  @override
  int get hashCode => shape.hashCode;
}

// Large dark-mode surfaces use tonal emphasis, not the near-white primary
// intended for small buttons. Keep the matching foreground with each role.
({Color background, Color foreground}) overviewColors(
  ColorScheme scheme,
  int tone,
) {
  if (scheme.brightness == Brightness.dark && (tone == 0 || tone == 2)) {
    return (
      background: Color.alphaBlend(
        (tone == 0 ? scheme.primary : scheme.tertiary).withValues(
          alpha: tone == 0 ? .22 : .12,
        ),
        scheme.surfaceContainerHigh,
      ),
      foreground: scheme.onSurface,
    );
  }
  return switch (tone) {
    0 => (background: scheme.primary, foreground: scheme.onPrimary),
    1 => (
      background: scheme.secondaryContainer,
      foreground: scheme.onSecondaryContainer,
    ),
    2 => (
      background: scheme.tertiaryContainer,
      foreground: scheme.onTertiaryContainer,
    ),
    _ => (
      background: scheme.surfaceContainerHigh,
      foreground: scheme.onSurface,
    ),
  };
}

class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.icon,
    required this.value,
    required this.label,
    this.tone = 0,
    this.shape = M3ContentShape.square,
    this.onTap,
    this.onLongPress,
    this.valueFontSize,
  });
  final IconData icon;
  final String value;
  final String label;
  final int tone;
  final M3ContentShape shape;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double? valueFontSize;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = overviewColors(scheme, tone);
    final background = colors.background;
    final foreground = colors.foreground;
    final cardShape = _m3ContentBorder(shape);
    return Card(
      margin: EdgeInsets.zero,
      color: background,
      shape: cardShape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        customBorder: cardShape,
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: _m3ShapeSafePadding(shape, vertical: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: foreground, size: 22),
                  const Spacer(),
                  if (onTap != null)
                    Icon(
                      Icons.arrow_outward_rounded,
                      color: foreground,
                      size: 16,
                    ),
                ],
              ),
              const Spacer(),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  maxLines: 1,
                  style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                    color: foreground,
                    height: 1.05,
                    fontSize: valueFontSize,
                    letterSpacing: -1,
                    fontWeight: MelodyScope.of(context).emphasisWeight,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: foreground),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class MoodCard extends StatelessWidget {
  const MoodCard(
    this.label,
    this.icon,
    this.tone, {
    super.key,
    this.shape = M3ContentShape.pill,
    this.onTap,
    this.onLongPress,
  });
  final String label;
  final IconData icon;
  final int tone;
  final M3ContentShape shape;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final background = switch (tone) {
      1 => scheme.secondaryContainer,
      2 => scheme.tertiaryContainer,
      _ => scheme.primaryContainer,
    };
    final foreground = switch (tone) {
      1 => scheme.onSecondaryContainer,
      2 => scheme.onTertiaryContainer,
      _ => scheme.onPrimaryContainer,
    };
    final border = _m3ContentBorder(shape);
    return Card(
      color: background,
      shape: border,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        customBorder: border,
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: _m3ShapeSafePadding(shape, vertical: 14),
          child: Row(
            children: [
              Icon(icon, color: foreground),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: foreground,
                    fontWeight: MelodyScope.of(context).emphasisWeight,
                    fontSize: 17,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ShortcutTile extends StatelessWidget {
  const ShortcutTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => MotionEntrance(
    child: MotionPress(
      child: Card(
        child: ListTile(
          leading: Icon(icon),
          title: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: MelodyScope.of(context).emphasisWeight,
            ),
          ),
          subtitle: Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: onTap,
        ),
      ),
    ),
  );
}

class _PlayerAction extends StatelessWidget {
  const _PlayerAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => MotionPress(
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          children: [
            Icon(icon),
            const SizedBox(height: 4),
            Text(label, style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
      ),
    ),
  );
}

class SettingsGroup extends StatelessWidget {
  const SettingsGroup(this.title, this.children, {super.key});
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 0, 8),
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: MelodyScope.of(context).emphasisWeight,
            ),
          ),
        ),
        for (var index = 0; index < children.length; index++)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Material(
              color: Theme.of(context).colorScheme.surfaceContainer,
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(index == 0 ? 24 : 4),
                bottom: Radius.circular(index == children.length - 1 ? 24 : 4),
              ),
              clipBehavior: Clip.antiAlias,
              child: MotionEntrance(
                order: index,
                child: MotionPress(child: children[index]),
              ),
            ),
          ),
      ],
    ),
  );
}

class SettingsAction extends StatelessWidget {
  const SettingsAction({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon),
    title: Text(
      title,
      style: TextStyle(fontWeight: MelodyScope.of(context).emphasisWeight),
    ),
    subtitle: Text(subtitle),
    trailing: const Icon(Icons.chevron_right_rounded),
    onTap: onTap,
  );
}

class SettingsSwitch extends StatelessWidget {
  const SettingsSwitch({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => SwitchListTile(
    secondary: Icon(icon),
    title: Text(
      title,
      style: TextStyle(fontWeight: MelodyScope.of(context).emphasisWeight),
    ),
    subtitle: Text(subtitle),
    value: value,
    onChanged: onChanged,
  );
}

String _duration(Duration value) {
  final safe = value.isNegative ? Duration.zero : value;
  final m = safe.inMinutes;
  final s = safe.inSeconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

Future<void> _createPlaylist(
  BuildContext context, {
  bool localOnly = false,
}) async {
  final controller = TextEditingController();
  final state = MelodyScope.of(context);
  var local = true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: const Text('新建歌单'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '歌单名称',
                  border: OutlineInputBorder(),
                ),
              ),
              if (state.loggedIn && !localOnly) ...[
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: true,
                        icon: Icon(Icons.phone_android_rounded),
                        label: Text('本地歌单'),
                      ),
                      ButtonSegment(
                        value: false,
                        icon: Icon(Icons.cloud_rounded),
                        label: Text('网易云歌单'),
                      ),
                    ],
                    selected: {local},
                    onSelectionChanged: (selection) =>
                        setDialogState(() => local = selection.first),
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('创建'),
          ),
        ],
      ),
    ),
  );
  if (ok == true) {
    state.createPlaylist(controller.text, local: localOnly || local);
  }
  controller.dispose();
}

Future<void> _fontWeightSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        final state = MelodyScope.of(context);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('全局字重', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                Text(
                  '同时调整标题、正文、歌词和导航标签。',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 0, label: Text('轻盈')),
                      ButtonSegment(value: 1, label: Text('标准')),
                      ButtonSegment(value: 2, label: Text('清晰')),
                    ],
                    selected: {state.fontWeightLevel},
                    onSelectionChanged: (selection) {
                      state.setFontWeightLevel(selection.first);
                      Navigator.pop(context);
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

Future<void> _qualitySheet(BuildContext context) => showModalBottomSheet(
  context: context,
  showDragHandle: true,
  builder: (context) {
    final state = MelodyScope.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '音质',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: MelodyScope.of(context).emphasisWeight,
              ),
            ),
            RadioGroup<AudioQuality>(
              groupValue: state.quality,
              onChanged: (value) {
                if (value != null) state.setQuality(value);
                Navigator.pop(context);
              },
              child: Column(
                children: AudioQuality.values
                    .map(
                      (q) => RadioListTile<AudioQuality>(
                        title: Text(q.label),
                        subtitle: Text(
                          q == AudioQuality.lossless || q == AudioQuality.hires
                              ? '无损音频 · 取决于账号权益与来源'
                              : '${q.kbps} kbps',
                        ),
                        value: q,
                      ),
                    )
                    .toList(),
              ),
            ),
          ],
        ),
      ),
    );
  },
);

Future<void> _showQueue(BuildContext context) {
  var positionedAtCurrent = false;
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    sheetAnimationStyle: const AnimationStyle(
      duration: Duration(milliseconds: 420),
      reverseDuration: Duration(milliseconds: 260),
    ),
    builder: (context) {
      final state = MelodyScope.of(context);
      final currentIndex = state.queue.indexWhere(
        (track) => track.id == state.current.id,
      );
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: .7,
        builder: (context, controller) {
          if (!positionedAtCurrent && currentIndex > 0) {
            positionedAtCurrent = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!controller.hasClients) return;
              const itemExtent = 70.0;
              controller.jumpTo(
                (currentIndex * itemExtent).clamp(
                  0.0,
                  controller.position.maxScrollExtent,
                ),
              );
            });
          }
          // 内容在面板展开时淡入并上移，与队列按钮的图标变形衔接。
          return TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 380),
            curve: Curves.easeOutCubic,
            builder: (context, t, child) => Opacity(
              opacity: t,
              child: Transform.translate(
                offset: Offset(0, 28 * (1 - t)),
                child: child,
              ),
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 12, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '播放队列',
                              style: Theme.of(context).textTheme.headlineSmall
                                  ?.copyWith(
                                    fontWeight: MelodyScope.of(
                                      context,
                                    ).emphasisWeight,
                                  ),
                            ),
                            Text(
                              '${state.queue.length} 首 · 长按拖动调整顺序',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: state.queue.length <= 1
                            ? null
                            : () async {
                                final confirmed = await showDialog<bool>(
                                  context: context,
                                  builder: (context) => AlertDialog(
                                    icon: const Icon(
                                      Icons.playlist_remove_rounded,
                                    ),
                                    title: const Text('清空接下来播放？'),
                                    content: const Text('正在播放的歌曲会保留。'),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(context, false),
                                        child: const Text('取消'),
                                      ),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(context, true),
                                        child: const Text('清空'),
                                      ),
                                    ],
                                  ),
                                );
                                if (confirmed == true) {
                                  state.clearUpcomingQueue();
                                }
                              },
                        icon: const Icon(Icons.playlist_remove_rounded),
                        label: const Text('清空'),
                      ),
                    ],
                  ),
                ),
                if (state.queue.isEmpty)
                  const Expanded(child: Center(child: Text('队列为空，去选一首歌吧')))
                else
                  Expanded(
                    child: ReorderableListView.builder(
                      scrollController: controller,
                      itemExtent: 70,
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                      buildDefaultDragHandles: false,
                      itemCount: state.queue.length,
                      onReorder: state.reorderQueue,
                      proxyDecorator: (child, index, animation) =>
                          AnimatedBuilder(
                            animation: animation,
                            builder: (context, child) => Material(
                              elevation: 3 * animation.value,
                              color: Colors.transparent,
                              shape: RoundedSuperellipseBorder(
                                borderRadius: BorderRadius.circular(
                                  28 - 8 * animation.value,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: child,
                            ),
                            child: child,
                          ),
                      itemBuilder: (context, i) {
                        final track = state.queue[i];
                        final isCurrent = track.id == state.current.id;
                        return Padding(
                          key: ValueKey(track.id),
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Material(
                            color: isCurrent
                                ? Theme.of(
                                    context,
                                  ).colorScheme.secondaryContainer
                                : Colors.transparent,
                            shape: RoundedSuperellipseBorder(
                              borderRadius: BorderRadius.circular(
                                isCurrent ? 20 : 28,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: ListTile(
                              leading: Cover(
                                track: track,
                                size: 48,
                                radius: 14,
                              ),
                              title: Text(
                                track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                isCurrent
                                    ? '正在播放 · ${track.artist}'
                                    : track.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () {
                                state.playTrack(track, from: state.queue);
                                Navigator.pop(context);
                              },
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: isCurrent ? '正在播放' : '从队列移除',
                                    onPressed: isCurrent
                                        ? null
                                        : () => state.removeFromQueue(track),
                                    icon: Icon(
                                      isCurrent
                                          ? Icons.graphic_eq_rounded
                                          : Icons.remove_circle_outline_rounded,
                                    ),
                                  ),
                                  ReorderableDragStartListener(
                                    index: i,
                                    child: const Padding(
                                      padding: EdgeInsets.all(12),
                                      child: Icon(Icons.drag_handle_rounded),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      );
    },
  );
}

List<String> _parseArtistNames(String rawArtist) {
  final parts = rawArtist
      .split(RegExp(r'\s*(?:[/、&,，]|feat\.?|ft\.?)\s*', caseSensitive: false))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toSet()
      .toList();
  return parts.isEmpty ? [rawArtist.trim()] : parts;
}

Future<void> _triggerArtistSearchFromPlayer(
  BuildContext context,
  MelodyState state,
  String rawArtist,
) async {
  final cleaned = rawArtist.trim();
  if (cleaned.isEmpty || cleaned == '未知艺术家') return;

  final artists = _parseArtistNames(cleaned);
  String? chosenArtist;

  if (artists.length <= 1) {
    chosenArtist = artists.first;
  } else {
    chosenArtist = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetCtx) {
        final scheme = Theme.of(sheetCtx).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Text(
                    '查看歌手歌曲',
                    style: Theme.of(sheetCtx).textTheme.titleMedium?.copyWith(
                      fontWeight: state.emphasisWeight,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                for (final artist in artists)
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    leading: CircleAvatar(
                      backgroundColor: scheme.primaryContainer,
                      foregroundColor: scheme.onPrimaryContainer,
                      child: const Icon(Icons.person_search_rounded, size: 20),
                    ),
                    title: Text(
                      artist,
                      style: TextStyle(fontWeight: state.emphasisWeight),
                    ),
                    subtitle: Text('搜索「$artist」的全部热曲'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.pop(sheetCtx, artist),
                  ),
                if (artists.length > 1)
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    leading: CircleAvatar(
                      backgroundColor: scheme.secondaryContainer,
                      foregroundColor: scheme.onSecondaryContainer,
                      child: const Icon(Icons.people_alt_rounded, size: 20),
                    ),
                    title: Text(cleaned),
                    subtitle: const Text('搜索合作曲目'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.pop(sheetCtx, cleaned),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  if (chosenArtist == null || chosenArtist.isEmpty || !context.mounted) return;

  Navigator.of(context, rootNavigator: true).popUntil((route) => route.isFirst);
  await state.jumpToSearch(chosenArtist);
}

Future<void> _trackActions(
  BuildContext context,
  Track track,
) => showModalBottomSheet(
  context: context,
  showDragHandle: true,
  builder: (context) {
    final state = MelodyScope.of(context);
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: Cover(track: track, size: 52, radius: 14),
            title: Text(
              track.title,
              style: TextStyle(fontWeight: state.emphasisWeight),
            ),
            subtitle: Text(track.artist),
          ),
          ListTile(
            leading: const Icon(Icons.queue_play_next_rounded),
            title: const Text('下一首播放'),
            onTap: () {
              state.enqueueNext(track);
              Navigator.pop(context);
            },
          ),
          if (track.artist.trim().isNotEmpty && track.artist.trim() != '未知艺术家')
            ListTile(
              leading: const Icon(Icons.person_search_rounded),
              title: Text('搜索歌手「${track.artist}」'),
              onTap: () {
                Navigator.pop(context);
                _triggerArtistSearchFromPlayer(context, state, track.artist);
              },
            ),
          ListTile(
            leading: const Icon(Icons.playlist_add_rounded),
            title: const Text('添加到歌单'),
            onTap: () {
              Navigator.pop(context);
              _choosePlaylist(context, track);
            },
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  },
);

Future<void> _lyricHighlightStyleSheet(BuildContext context) async {
  final state = MelodyScope.of(context);
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('歌词高亮风格', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 6),
            Text(
              '选择当前演唱歌词与已播歌词的高亮呈现方式。',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 14),
            for (final style in LyricHighlightStyle.values)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  style == LyricHighlightStyle.glowWhite
                      ? Icons.auto_awesome_rounded
                      : Icons.palette_rounded,
                ),
                title: Text(style.label),
                subtitle: Text(style.description),
                trailing: state.lyricHighlightStyle == style
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () {
                  state.setLyricHighlightStyle(style);
                  Navigator.pop(context);
                },
              ),
          ],
        ),
      ),
    ),
  );
}

Future<void> _lyricDockHideDelaySheet(BuildContext context) async {
  final state = MelodyScope.of(context);
  const options = [
    (3, '3 秒', '快速收起底栏，沉浸展现歌词'),
    (5, '5 秒（推荐）', '默认平衡延时，兼顾操作与沉浸'),
    (8, '8 秒', '更宽松的保留时间'),
    (15, '15 秒', '长时间停留后再隐藏'),
    (0, '从不隐藏（常驻）', '底栏常驻屏幕底部，不自动隐藏'),
  ];
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('底栏自动隐藏时间', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 6),
            Text(
              '歌词界面无滑动和触摸交互时，底栏播放控制器的隐藏延迟。',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 14),
            for (final opt in options)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  opt.$1 == 0 ? Icons.pin_drop_rounded : Icons.timer_outlined,
                ),
                title: Text(opt.$2),
                subtitle: Text(opt.$3),
                trailing: state.lyricDockHideDelaySeconds == opt.$1
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () {
                  state.setLyricDockHideDelaySeconds(opt.$1);
                  Navigator.pop(context);
                },
              ),
          ],
        ),
      ),
    ),
  );
}

Future<void> _lyricFrameRateSheet(BuildContext context) async {
  final state = MelodyScope.of(context);
  const choices = [15, 24, 30, 45, 60];
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('歌词动画帧率', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 6),
            Text(
              '只限制逐字高亮更新；换行弹簧独立运行。较低帧率更省电，较高帧率更紧跟快歌。',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final fps in choices)
                  ChoiceChip(
                    avatar: fps == 30
                        ? const Icon(Icons.auto_awesome_rounded, size: 18)
                        : null,
                    label: Text('$fps FPS'),
                    selected: state.lyricFrameRate == fps,
                    onSelected: (_) {
                      state.setLyricFrameRate(fps);
                      Navigator.pop(context);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '30 FPS 在功耗和流畅度之间更平衡，并且是默认值。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> _lyricScrollMotionSheet(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) {
      final state = MelodyScope.of(context);
      final scheme = Theme.of(context).colorScheme;
      Widget parameterSlider({
        required String title,
        required String description,
        required double value,
        required double min,
        required double max,
        required int divisions,
        required ValueChanged<double> onChanged,
      }) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(title)),
              Text(
                value.toStringAsFixed(1),
                style: TextStyle(color: scheme.primary),
              ),
            ],
          ),
          Text(description, style: Theme.of(context).textTheme.bodySmall),
          Slider(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            label: value.toStringAsFixed(1),
            onChanged: onChanged,
            onChangeEnd: (_) => state.saveLyricScrollMotion(),
          ),
        ],
      );

      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('换行弹簧', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 6),
              const Text('仅调整歌词换行时的纵向跟随；逐字高亮、字号缩放和强调动画不会改变。'),
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final preset in LyricScrollPreset.values.where(
                    (item) => item != LyricScrollPreset.custom,
                  ))
                    ChoiceChip(
                      avatar: preset == LyricScrollPreset.balanced
                          ? const Icon(Icons.auto_awesome_rounded, size: 18)
                          : preset == LyricScrollPreset.efficient
                          ? const Icon(Icons.battery_saver_rounded, size: 18)
                          : null,
                      label: Text(preset.label),
                      selected: state.lyricScrollPreset == preset,
                      onSelected: (_) => state.setLyricScrollPreset(preset),
                    ),
                  if (state.lyricScrollPreset == LyricScrollPreset.custom)
                    const Chip(label: Text('自定义')),
                ],
              ),
              const SizedBox(height: 22),
              parameterSlider(
                title: '响应速度',
                description: '数值越高，当前歌词越快追上目标位置。',
                value: state.lyricScrollStiffness,
                min: 80,
                max: 420,
                divisions: 68,
                onChanged: (value) =>
                    state.previewLyricScrollMotion(stiffness: value),
              ),
              parameterSlider(
                title: '阻尼',
                description: '数值越高越稳，越低则回弹和惯性更明显。',
                value: state.lyricScrollDamping,
                min: 8,
                max: 48,
                divisions: 40,
                onChanged: (value) =>
                    state.previewLyricScrollMotion(damping: value),
              ),
              parameterSlider(
                title: '质量',
                description: '数值越高越有重量感，停止所需时间也会增加。',
                value: state.lyricScrollMass,
                min: .5,
                max: 2,
                divisions: 30,
                onChanged: (value) =>
                    state.previewLyricScrollMotion(mass: value),
              ),
              const SizedBox(height: 6),
              Text(
                '“自然”接近 AMLL 的克制弹性；老旧设备建议选择“省电”并配合 24 FPS。参数会从下一次换行开始生效。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> _lyricSourceOrderSheet(BuildContext context) async {
  final state = MelodyScope.of(context);
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => AnimatedBuilder(
      animation: state,
      builder: (context, _) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('歌词来源排序', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 8),
              const Text(
                '自动获取与搜索排序均遵循此顺序；开启「逐字歌词优先」时，会在带逐字时间轴的来源中按此顺序优先选择。',
              ),
              const SizedBox(height: 12),
              for (
                var index = 0;
                index < state.lyricSourceOrder.length;
                index++
              )
                ListTile(
                  leading: CircleAvatar(child: Text((index + 1).toString())),
                  title: Text(state.lyricSourceOrder[index].label),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: '上移',
                        icon: const Icon(Icons.keyboard_arrow_up_rounded),
                        onPressed: index == 0
                            ? null
                            : () => state.moveLyricSource(index, index - 1),
                      ),
                      IconButton(
                        tooltip: '下移',
                        icon: const Icon(Icons.keyboard_arrow_down_rounded),
                        onPressed: index == state.lyricSourceOrder.length - 1
                            ? null
                            : () => state.moveLyricSource(index, index + 1),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<void> _lyricBackgroundSheet(BuildContext context) async {
  final state = MelodyScope.of(context);
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final live = MelodyScope.of(context);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '背景调节',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.gradient_rounded),
                  title: const Text('专辑背景'),
                  subtitle: const Text('在播放与歌词页显示封面取色背景'),
                  value: live.gradientPlayerBackground,
                  onChanged: (value) =>
                      live.setSetting('gradientPlayerBackground', value),
                ),
                if (live.gradientPlayerBackground) ...[
                  const Divider(height: 1),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.format_color_fill_rounded),
                    title: const Text('Spotify 式单色渐变'),
                    subtitle: const Text('开启：单色渐变；关闭：动态流光'),
                    value: live.singleColorPlayerBackground,
                    onChanged: (value) =>
                        live.setSetting('singleColorPlayerBackground', value),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.color_lens_rounded),
                    title: const Text('取色方案'),
                    subtitle: Text(live.coverColorStyle.label),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const CoverColorStyleScreen(),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    ),
  );
}

Future<void> _lyricDelaySheet(BuildContext context) async {
  final state = MelodyScope.of(context);
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final live = MelodyScope.of(context);
        final scheme = Theme.of(context).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '全局歌词校准',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const Spacer(),
                    if (live.lyricDelayMs != 0)
                      TextButton(
                        onPressed: () => live.setLyricDelay(0),
                        child: const Text('归零'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(Icons.timelapse_rounded),
                    const SizedBox(width: 10),
                    const Text('时间偏移'),
                    const Spacer(),
                    Text(
                      '${live.lyricDelayMs >= 0 ? '+' : ''}${live.lyricDelayMs} ms',
                      style: TextStyle(color: scheme.primary),
                    ),
                  ],
                ),
                Slider(
                  value: live.lyricDelayMs.toDouble(),
                  min: -5000,
                  max: 5000,
                  divisions: 100,
                  label: '${live.lyricDelayMs} ms',
                  onChanged: (value) => live.setLyricDelay(value.round()),
                ),
                Text(
                  '正数让歌词稍后出现，设置会对所有歌曲保存。如需为单曲切换其他歌词版本，请在歌词页右上角选择。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Future<void> _lyricPickerSheet(BuildContext context) async {
  final state = MelodyScope.of(context);
  final controller = TextEditingController(
    text: '${state.current.title} ${state.current.artist}'.trim(),
  );
  // 无论是否命中本地缓存，都默认列出可选歌词。
  if (!state.searchingLyrics &&
      (state.lyricChoices.isEmpty ||
          state.lyricChoicesTrackId != state.current.id)) {
    unawaited(state.searchLyrics(controller.text));
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) {
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: .85,
        minChildSize: .4,
        maxChildSize: .95,
        builder: (context, scrollController) {
          final live = MelodyScope.of(context);
          final scheme = Theme.of(context).colorScheme;
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: CustomScrollView(
                controller: scrollController,
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    sliver: SliverList.list(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '选择歌词',
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineSmall,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () {
                                final navigator = Navigator.of(context);
                                navigator.pop();
                                navigator.push(
                                  MaterialPageRoute(
                                    builder: (_) => const SettingsScreen(
                                      section: SettingsSection.lyrics,
                                    ),
                                  ),
                                );
                              },
                              icon: const Icon(
                                Icons.settings_outlined,
                                size: 18,
                              ),
                              label: const Text('更多设置'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilterChip(
                              avatar: const Icon(
                                Icons.translate_rounded,
                                size: 16,
                              ),
                              label: const Text('显示翻译'),
                              selected: live.showTranslation,
                              onSelected: (value) =>
                                  live.setSetting('showTranslation', value),
                            ),
                            FilterChip(
                              avatar: const Icon(
                                Icons.subtitles_outlined,
                                size: 16,
                              ),
                              label: const Text('日语注音'),
                              selected: live.showRuby,
                              onSelected: (value) =>
                                  live.setSetting('showRuby', value),
                            ),
                            FilterChip(
                              avatar: const Icon(
                                Icons.graphic_eq_rounded,
                                size: 16,
                              ),
                              label: const Text('逐字歌词'),
                              selected: live.karaokeLyrics,
                              onSelected: (value) {
                                live.setSetting('karaokeLyrics', value);
                                live.loadLyrics();
                              },
                            ),
                            ActionChip(
                              avatar: const Icon(
                                Icons.gradient_rounded,
                                size: 16,
                              ),
                              label: const Text('背景调节'),
                              onPressed: () => _lyricBackgroundSheet(context),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: controller,
                          textInputAction: TextInputAction.search,
                          onSubmitted: live.searchLyrics,
                          decoration: InputDecoration(
                            hintText: '模糊搜索歌曲、歌手或专辑',
                            prefixIcon: const Icon(Icons.manage_search_rounded),
                            suffixIcon: IconButton.filledTonal(
                              onPressed: () =>
                                  live.searchLyrics(controller.text),
                              icon: const Icon(Icons.search_rounded),
                            ),
                            filled: true,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(28),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            const Icon(Icons.timelapse_rounded, size: 20),
                            const SizedBox(width: 8),
                            const Text('全局歌词延迟'),
                            const Spacer(),
                            if (live.lyricDelayMs != 0)
                              TextButton(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                ),
                                onPressed: () => live.setLyricDelay(0),
                                child: const Text('归零'),
                              ),
                            Text(
                              '${live.lyricDelayMs >= 0 ? '+' : ''}${live.lyricDelayMs} ms',
                              style: TextStyle(color: scheme.primary),
                            ),
                          ],
                        ),
                        Slider(
                          value: live.lyricDelayMs.toDouble(),
                          min: -5000,
                          max: 5000,
                          divisions: 100,
                          label: '${live.lyricDelayMs} ms',
                          onChanged: (value) =>
                              live.setLyricDelay(value.round()),
                        ),
                      ],
                    ),
                  ),
                  if (live.searchingLyrics)
                    const SliverFillRemaining(
                      hasScrollBody: false,
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: MorphingLoadingIndicator()),
                      ),
                    )
                  else if (live.lyricChoices.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Center(
                          child: Text(
                            live.hasCachedCurrentLyrics
                                ? '当前使用本地缓存歌词\n未搜索到其他可选歌词'
                                : '没有找到可用歌词',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      sliver: SliverList.separated(
                        itemCount: live.lyricChoices.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final choice = live.lyricChoices[index];
                          return ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 4,
                            ),
                            leading: Cover(
                              track: choice.track,
                              size: 52,
                              radius: 16,
                            ),
                            title: Text(choice.track.title),
                            subtitle: Text(
                              '${choice.source} · ${choice.track.artist}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: Chip(
                              avatar: Icon(
                                choice.isWordSynced
                                    ? Icons.graphic_eq_rounded
                                    : Icons.subject_rounded,
                                size: 18,
                              ),
                              label: Text(choice.isWordSynced ? '逐字' : '普通'),
                            ),
                            onTap: () {
                              live.selectLyrics(choice);
                              Navigator.pop(context);
                            },
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
  controller.dispose();
}

Future<void> _serviceDialog(BuildContext context) async {
  final state = MelodyScope.of(context);
  final adapter = TextEditingController(text: state.adapterEndpoint);
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('授权音源适配器'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: adapter,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: '授权音源适配器（可选）',
                hintText: '仅填写你有权使用的服务',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              '应用不会绕过付费、地区限制或 DRM。请仅配置你部署或获准使用的服务。',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('保存'),
        ),
      ],
    ),
  );
  if (ok == true) {
    await state.updateSourceEndpoint(adapter.text);
  }
  adapter.dispose();
}

Future<void> _choosePlaylist(BuildContext context, Track track) async {
  final state = MelodyScope.of(context);
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                '添加到歌单',
                style: TextStyle(
                  fontWeight: MelodyScope.of(context).emphasisWeight,
                ),
              ),
              subtitle: Text('${track.sourceLabel} · 本地歌单支持所有音源'),
              trailing: IconButton.filledTonal(
                tooltip: '新建本地歌单',
                onPressed: () {
                  Navigator.pop(context);
                  _createPlaylist(context, localOnly: true);
                },
                icon: const Icon(Icons.add_rounded),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  const ListTile(
                    leading: Icon(Icons.phone_android_rounded),
                    title: Text('本地歌单'),
                  ),
                  if (state.playlists.isEmpty)
                    const Padding(
                      padding: EdgeInsets.fromLTRB(56, 4, 20, 16),
                      child: Text('还没有本地歌单，可点击右上角新建'),
                    ),
                  for (final playlist in state.playlists)
                    ListTile(
                      leading: const Icon(Icons.queue_music_rounded),
                      title: Text(playlist.name),
                      subtitle: Text('${playlist.displayTrackCount} 首 · 本地'),
                      onTap: () async {
                        Navigator.pop(context);
                        await state.addToPlaylist(track, playlist);
                      },
                    ),
                  if (state.cloudPlaylists.isNotEmpty) ...[
                    const Divider(height: 1),
                    const ListTile(
                      leading: Icon(Icons.cloud_rounded),
                      title: Text('网易云歌单'),
                    ),
                    for (final playlist in state.cloudPlaylists)
                      ListTile(
                        enabled: RegExp(r'^\d+$').hasMatch(track.id),
                        leading: const Icon(Icons.queue_music_rounded),
                        title: Text(playlist.name),
                        subtitle: Text(
                          !RegExp(r'^\d+$').hasMatch(track.id)
                              ? '其他音源歌曲不能写入网易云'
                              : '${playlist.displayTrackCount} 首 · 网易云',
                        ),
                        onTap: () async {
                          Navigator.pop(context);
                          await state.addToPlaylist(track, playlist);
                        },
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> _accountSheet(BuildContext context) async {
  final state = MelodyScope.of(context);
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: ArtworkAvatar(
              url: state.avatarUrl,
              diameter: 40,
              fallback: const Icon(Icons.person_rounded),
            ),
            title: Text(
              state.nickname,
              style: TextStyle(
                fontWeight: MelodyScope.of(context).emphasisWeight,
              ),
            ),
            subtitle: Text('网易云 UID ${state.userId}'),
          ),
          ListTile(
            leading: const Icon(Icons.sync_rounded),
            title: const Text('立即同步'),
            onTap: () {
              Navigator.pop(context);
              state.refreshAll();
            },
          ),
          ListTile(
            leading: Icon(
              Icons.logout_rounded,
              color: Theme.of(context).colorScheme.error,
            ),
            title: Text(
              '退出登录',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            onTap: () async {
              Navigator.pop(context);
              await state.logout();
            },
          ),
          const SizedBox(height: 12),
        ],
      ),
    ),
  );
}

class InstrumentalLyricStage extends StatelessWidget {
  const InstrumentalLyricStage({
    super.key,
    required this.playing,
    this.compact = false,
  });

  final bool playing;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '纯音乐',
      child: Align(
        alignment: compact
            ? const Alignment(-1, -.18)
            : const Alignment(-1, -.30),
        child: Padding(
          padding: EdgeInsets.only(
            left: compact ? 12 : 48,
            right: compact ? 12 : 36,
          ),
          child: Transform.scale(
            scale: 1.11,
            alignment: Alignment.centerLeft,
            child: InterludeWait(active: true, playing: playing),
          ),
        ),
      ),
    );
  }
}

class InterludeWait extends StatefulWidget {
  const InterludeWait({
    super.key,
    required this.active,
    required this.playing,
    this.start,
    this.end,
    this.positionListenable,
    this.colors,
  });

  final bool active;
  final bool playing;
  final Duration? start;
  final Duration? end;
  final ValueListenable<Duration>? positionListenable;
  final List<Color>? colors;

  @override
  State<InterludeWait> createState() => _InterludeWaitState();
}

class _InterludeWaitState extends State<InterludeWait>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );

  @override
  void initState() {
    super.initState();
    _syncMotion();
  }

  @override
  void didUpdateWidget(covariant InterludeWait oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncMotion();
  }

  void _syncMotion() {
    if (widget.active && widget.playing) {
      if (!controller.isAnimating) controller.repeat();
    } else {
      controller.stop();
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  double _computeProgress(Duration? position) {
    final start = widget.start;
    final end = widget.end;
    if (start == null || end == null || position == null) return 1.0;
    final totalUs = (end - start).inMicroseconds;
    if (totalUs <= 0) return 1.0;
    return ((position - start).inMicroseconds / totalUs).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final palette = widget.colors;
    final colors = palette != null && palette.isNotEmpty
        ? [
            albumLyricRoleColor(palette, isDark, 0),
            albumLyricRoleColor(palette, isDark, 1),
            albumLyricRoleColor(palette, isDark, 2),
          ]
        : [scheme.primary, scheme.secondary, scheme.tertiary];
    final hasTimeline =
        widget.start != null &&
        widget.end != null &&
        widget.positionListenable != null;
    final listenable = widget.positionListenable != null
        ? Listenable.merge([controller, widget.positionListenable!])
        : controller;

    return Semantics(
      label: '间奏',
      child: AnimatedBuilder(
        animation: listenable,
        builder: (context, _) {
          final progress = _computeProgress(widget.positionListenable?.value);
          // Fade out and scale down in the last 8% right before vocals enter.
          final exitFactor = hasTimeline && progress > .92
              ? ((1.0 - progress) / .08).clamp(0.0, 1.0)
              : 1.0;
          final enterFactor = hasTimeline && progress < .06
              ? (progress / .06).clamp(0.0, 1.0)
              : 1.0;
          final envelope = Curves.easeOutCubic.transform(
            math.min(enterFactor, exitFactor),
          );

          return Opacity(
            opacity: envelope.clamp(0.0, 1.0),
            child: Transform.scale(
              scale: .88 + .12 * envelope,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(3, (index) {
                  // Sequential progress for each of the 3 items:
                  // Item 0: 0.0 -> 0.36, Item 1: 0.31 -> 0.67, Item 2: 0.62 -> 0.98
                  final segStart = index * .31;
                  final segSpan = .36;
                  final nodeFill = hasTimeline
                      ? ((progress - segStart) / segSpan).clamp(0.0, 1.0)
                      : 1.0;
                  final isReached = !hasTimeline || nodeFill > .02;

                  // Keep the original vertical floating motion for all 3 items.
                  final phase = controller.value * math.pi * 2 - index * .72;
                  final offset = widget.active ? math.sin(phase) * 5.5 : 0.0;
                  final itemColor = colors[index];

                  // Cycle continuously between 4-lobe Clover and Hexagon once reached,
                  // while morphing smoothly from a small circle dot as nodeFill progresses.
                  final cycleWave =
                      .5 -
                      .5 *
                          math.cos(
                            (controller.value + index * .28) * math.pi * 2,
                          );
                  final itemScale =
                      .68 + .38 * Curves.easeOutBack.transform(nodeFill);
                  final itemOpacity =
                      .36 + .64 * Curves.easeOutCubic.transform(nodeFill);

                  return Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Transform.translate(
                      offset: Offset(0, -offset),
                      child: SizedBox(
                        width: 24,
                        height: 28,
                        child: Center(
                          child: Opacity(
                            opacity: itemOpacity.clamp(0.0, 1.0),
                            child: Transform.scale(
                              scale: itemScale.clamp(0.0, 1.4),
                              child: CustomPaint(
                                size: const Size.square(18),
                                painter: _M3ECloverHexagonCyclePainter(
                                  activation: nodeFill,
                                  cycle: isReached ? cycleWave : 0.0,
                                  rotation:
                                      (controller.value + index * .33) *
                                      math.pi *
                                      2,
                                  color: itemColor,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _M3ECloverHexagonCyclePainter extends CustomPainter {
  const _M3ECloverHexagonCyclePainter({
    required this.activation,
    required this.cycle,
    required this.rotation,
    required this.color,
  });

  final double activation;
  final double cycle;
  final double rotation;
  final Color color;

  // 24-vertex radial profiles so both 4-fold Clover (period 6) and
  // 6-fold Hexagon (period 4) are exact and symmetric:
  // - Clover: 4 rounded lobes with 4 deep pinched waists
  // - Hexagon: 6 rounded corners with 6 flat edges (cos(pi/6) ≈ 0.866)
  static double _cloverRadius(int i) {
    final theta = i * math.pi * 2 / 24;
    return .86 + .24 * math.cos(4 * theta);
  }

  static double _hexagonRadius(int i) {
    final step = i % 4;
    return switch (step) {
      0 => 1.05,
      1 || 3 => .93,
      _ => .87,
    };
  }

  @override
  void paint(Canvas canvas, Size size) {
    final act = Curves.easeOutCubic.transform(activation.clamp(0.0, 1.0));
    final hexMix = Curves.easeInOutCubic.transform(cycle.clamp(0.0, 1.0));
    final center = size.center(Offset.zero);
    final radius = size.shortestSide * .44;
    const count = 24;
    final points = <Offset>[];

    for (var i = 0; i < count; i++) {
      final clover = _cloverRadius(i);
      final hexagon = _hexagonRadius(i);
      final targetShape = clover + (hexagon - clover) * hexMix;
      // Morph from pure circle (1.0) into the Clover <-> Hexagon cycle as progress fills.
      final factor = 1.0 + (targetShape - 1.0) * act;
      final angle =
          -math.pi / 2 + i * math.pi * 2 / count + rotation * .5 * act;
      points.add(
        center + Offset(math.cos(angle), math.sin(angle)) * radius * factor,
      );
    }

    final path = Path();
    final firstMid = Offset.lerp(points.last, points.first, .5)!;
    path.moveTo(firstMid.dx, firstMid.dy);
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final n = points[(i + 1) % points.length];
      final mid = Offset.lerp(p, n, .5)!;
      path.quadraticBezierTo(p.dx, p.dy, mid.dx, mid.dy);
    }
    path.close();

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(covariant _M3ECloverHexagonCyclePainter oldDelegate) =>
      oldDelegate.activation != activation ||
      oldDelegate.cycle != cycle ||
      oldDelegate.rotation != rotation ||
      oldDelegate.color != color;
}

class M3EWavyProgressIndicator extends StatefulWidget {
  const M3EWavyProgressIndicator({
    super.key,
    required this.value,
    this.onChanged,
    this.height = 28,
    this.animate = true,
    this.indeterminate = false,
    this.color,
    this.trackColor,
  });

  final double value;
  final ValueChanged<double>? onChanged;
  final double height;
  final bool animate;
  final bool indeterminate;
  final Color? color;
  final Color? trackColor;

  @override
  State<M3EWavyProgressIndicator> createState() =>
      _M3EWavyProgressIndicatorState();
}

class _M3EWavyProgressIndicatorState extends State<M3EWavyProgressIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController phase = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  final ValueNotifier<double> sampledPhase = ValueNotifier(0);
  Duration nextSample = Duration.zero;
  bool efficientRendering = true;

  @override
  void initState() {
    super.initState();
    phase.addListener(_samplePhase);
    if (widget.indeterminate) phase.repeat();
  }

  void _samplePhase() {
    final elapsed = phase.lastElapsedDuration ?? Duration.zero;
    final interval = efficientRendering
        ? const Duration(microseconds: 33333)
        : const Duration(microseconds: 16667);
    if (elapsed < nextSample) return;
    nextSample = elapsed + interval;
    sampledPhase.value = phase.value;
  }

  @override
  void didUpdateWidget(covariant M3EWavyProgressIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.indeterminate && !phase.isAnimating) {
      phase.repeat();
    } else if (!widget.indeterminate && phase.isAnimating) {
      phase.stop();
    }
  }

  @override
  void dispose() {
    phase.removeListener(_samplePhase);
    phase.dispose();
    sampledPhase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    efficientRendering = MelodyScope.read(context).efficientRendering;
    final value = widget.value.clamp(0.0, 1.0);
    final scheme = Theme.of(context).colorScheme;
    void update(double x, double width) {
      widget.onChanged?.call((x / width).clamp(0.0, 1.0));
    }

    return Semantics(
      slider: widget.onChanged != null && !widget.indeterminate,
      label: widget.indeterminate ? '正在准备播放' : '播放进度',
      value: widget.indeterminate ? null : '${(value * 100).round()}%',
      child: LayoutBuilder(
        builder: (context, constraints) => GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTapDown: widget.onChanged == null
              ? null
              : (details) =>
                    update(details.localPosition.dx, constraints.maxWidth),
          onHorizontalDragUpdate: widget.onChanged == null
              ? null
              : (details) =>
                    update(details.localPosition.dx, constraints.maxWidth),
          child: SizedBox(
            height: widget.height,
            width: double.infinity,
            child: CustomPaint(
              painter: _WavyProgressPainter(
                value: value,
                phase: sampledPhase,
                indeterminate: widget.indeterminate,
                color: widget.color ?? scheme.primary,
                trackColor:
                    widget.trackColor ??
                    Color.lerp(
                      scheme.secondaryContainer,
                      scheme.onSecondaryContainer,
                      .22,
                    )!,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WavyProgressPainter extends CustomPainter {
  _WavyProgressPainter({
    required this.value,
    required this.phase,
    required this.indeterminate,
    required this.color,
    required this.trackColor,
  }) : super(repaint: phase);

  final double value;
  final ValueListenable<double> phase;
  final bool indeterminate;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    // Material 3 Expressive linear indicator tokens.
    const stroke = 4.0;
    const gap = 4.0;
    const stopSize = 4.0;
    final centerY = size.height / 2;
    final progressX = size.width * value;
    final activeEnd = progressX;
    final trackStart = math.min(size.width, progressX + gap + stroke);
    final stopDiameter = math.min(
      stopSize,
      math.max(0.0, size.width - progressX),
    );
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;

    if (indeterminate) {
      final trackEnd = size.width - stopSize - gap - stroke / 2;
      strokePaint.color = trackColor;
      canvas.drawLine(
        Offset(stroke / 2, centerY),
        Offset(trackEnd, centerY),
        strokePaint,
      );
      canvas.drawCircle(
        Offset(size.width - stopSize / 2, centerY),
        stopSize / 2,
        Paint()..color = trackColor,
      );

      final segment = size.width * .28;
      final travel = Curves.easeInOutCubic.transform(phase.value);
      final head = -segment + (size.width + segment * 2) * travel;
      final activeStart = (head - segment).clamp(0.0, size.width);
      final activeEnd = head.clamp(0.0, size.width);
      if (activeEnd > activeStart) {
        strokePaint.color = color;
        canvas.drawLine(
          Offset(activeStart, centerY),
          Offset(activeEnd, centerY),
          strokePaint,
        );
      }
      return;
    }

    final trackEnd = size.width - stopSize - gap - stroke / 2;
    if (trackStart < trackEnd) {
      strokePaint.color = trackColor;
      canvas.drawLine(
        Offset(trackStart, centerY),
        Offset(trackEnd, centerY),
        strokePaint,
      );
    }
    if (stopDiameter > 0) {
      canvas.drawCircle(
        Offset(size.width - stopDiameter / 2, centerY),
        stopDiameter / 2,
        Paint()..color = trackColor,
      );
    }

    if (activeEnd <= 0) return;
    strokePaint.color = color;
    final lineStart = math.min(stroke / 2, activeEnd);
    if (activeEnd > lineStart) {
      canvas.drawLine(
        Offset(lineStart, centerY),
        Offset(activeEnd, centerY),
        strokePaint,
      );
    }
    canvas.drawCircle(
      Offset(activeEnd, centerY),
      stroke / 2,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _WavyProgressPainter oldDelegate) =>
      value != oldDelegate.value ||
      indeterminate != oldDelegate.indeterminate ||
      color != oldDelegate.color ||
      trackColor != oldDelegate.trackColor;
}

void _info(BuildContext context, String title, String body) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(title),
    content: Text(body),
    actions: [
      FilledButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('知道了'),
      ),
    ],
  ),
);

/// 与播放界面单色背景一致的上深下浅渐变。
List<Color> _miniGradient(MelodyState state, ColorScheme scheme) =>
    AlbumBackground.gradientColors(
      state.coverPalette,
      scheme.brightness == Brightness.dark,
    );

Color _miniForeground(List<Color> gradient) =>
    ThemeData.estimateBrightnessForColor(gradient.first) == Brightness.dark
    ? Colors.white
    : const Color(0xFF1B1B1F);

class _MiniGradientFill extends StatelessWidget {
  const _MiniGradientFill({required this.colors});
  final List<Color> colors;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
        ),
      ),
    ),
  );
}

/// 迷你播放器左右滑动切歌：跟手位移，松手越过阈值后滑出并从另一侧滑入。
class _MiniSwipeSkip extends StatefulWidget {
  const _MiniSwipeSkip({
    required this.onSkip,
    required this.child,
    this.clipWhenSliding = true,
  });
  final ValueChanged<int> onSkip;
  final Widget child;
  final bool clipWhenSliding;

  @override
  State<_MiniSwipeSkip> createState() => _MiniSwipeSkipState();
}

class _MiniSwipeSkipState extends State<_MiniSwipeSkip>
    with SingleTickerProviderStateMixin {
  late final AnimationController _offset = AnimationController.unbounded(
    vsync: this,
  );
  double _width = 1;
  bool _busy = false;

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  void _update(DragUpdateDetails details) {
    if (_busy) return;
    _offset.value = (_offset.value + (details.primaryDelta ?? 0) / _width)
        .clamp(-1.0, 1.0);
  }

  Future<void> _end(DragEndDetails details) async {
    if (_busy) return;
    final velocity = (details.primaryVelocity ?? 0) / _width;
    final dx = _offset.value;
    final commit = dx.abs() > .28 || (velocity.abs() > 1.4 && dx != 0);
    if (!commit) {
      await _offset.animateTo(
        0,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutBack,
      );
      return;
    }
    _busy = true;
    final direction = dx.abs() > .28 ? dx.sign : velocity.sign;
    try {
      await _offset.animateTo(
        direction,
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeIn,
      );
      if (!mounted) return;
      // 向左滑 = 下一首，向右滑 = 上一首。
      widget.onSkip(direction < 0 ? 1 : -1);
      _offset.value = -direction * .5;
      await _offset.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      _width = constraints.maxWidth.isFinite && constraints.maxWidth > 0
          ? constraints.maxWidth
          : 1;
      return GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragUpdate: _update,
        onHorizontalDragEnd: _end,
        onHorizontalDragCancel: () {
          if (!_busy) {
            _offset.animateTo(0, duration: const Duration(milliseconds: 200));
          }
        },
        child: AnimatedBuilder(
          animation: _offset,
          child: RepaintBoundary(child: widget.child),
          builder: (context, child) {
            final value = _offset.value;
            if (value == 0) return child!;
            final translated = FractionalTranslation(
              translation: Offset(value, 0),
              child: Opacity(
                opacity: (1 - value.abs() * 1.2).clamp(0.0, 1.0),
                child: child,
              ),
            );
            return widget.clipWhenSliding
                ? ClipRect(child: translated)
                : translated;
          },
        ),
      );
    },
  );
}

/// 播放队列按钮：打开时图标旋转变形并轻微收缩，关闭后弹回。
class _QueueButton extends StatefulWidget {
  const _QueueButton({required this.color});
  final Color color;

  @override
  State<_QueueButton> createState() => _QueueButtonState();
}

class _QueueButtonState extends State<_QueueButton> {
  bool _open = false;

  Future<void> _toggle() async {
    if (_open) return;
    setState(() => _open = true);
    await _showQueue(context);
    if (mounted) setState(() => _open = false);
  }

  @override
  Widget build(BuildContext context) => AnimatedScale(
    scale: _open ? .86 : 1,
    duration: const Duration(milliseconds: 260),
    curve: Curves.easeOutBack,
    child: IconButton(
      tooltip: '播放队列',
      onPressed: _toggle,
      color: widget.color,
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) => RotationTransition(
          turns: Tween(begin: .75, end: 1.0).animate(animation),
          child: ScaleTransition(
            scale: animation,
            child: FadeTransition(opacity: animation, child: child),
          ),
        ),
        child: Icon(
          _open ? Icons.expand_more_rounded : Icons.queue_music_rounded,
          key: ValueKey(_open),
        ),
      ),
    ),
  );
}
