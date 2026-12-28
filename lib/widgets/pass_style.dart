import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../models/recipe_model.dart';
import '../screens/recipe_detail_screen.dart';
import '../services/cook_launcher.dart';
import '../services/cook_progress.dart';
import '../services/purchase_service.dart';
import '../services/recipe_extras.dart';
import '../services/recipe_text.dart';

/// The 'on the pass' look: orange heat from above, black bubbles for names,
/// a round Cook Mode button on every dish, and paper tickets for its parts.
class Pass {
  Pass._();

  static const Color flame = Color(0xFFF58220);
  static const Color ember = Color(0xFFFF9A3D); // orange that reads on black
  static const Color ink = Color(0xFF17130F);
  static const Color soft = Color(0xFF5C4A3C);
  static const Color cream = Color(0xFFFFF6EC);
  static const Color paper = Color(0xFFFFF4E0);

  static const String display = 'Playfair Display';
  static const String body = 'DM Sans';

  static TextStyle heading(double size) => TextStyle(
        fontFamily: display,
        fontWeight: FontWeight.w900,
        fontSize: size,
        height: 1.05,
        letterSpacing: -size * .02,
        // Numbers as tall as capitals; the font's own drop below the line
        fontFeatures: const [FontFeature.liningFigures()],
        color: ink,
      );

  static TextStyle text(double size,
          {FontWeight weight = FontWeight.w400,
          Color color = ink,
          double height = 1.45}) =>
      TextStyle(
        fontFamily: body,
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
      );

  /// Tickets warm from cream to Yes Chef orange, part by part.
  static Color ticket(int i, int count) => count < 2
      ? paper
      : Color.lerp(paper, flame, math.pow(i / (count - 1), 1.15).toDouble())!;

  /// Light theme for these screens. The paywall, legal pages and their sheets
  /// keep the app's dark theme.
  static final ThemeData theme = ThemeData(
    brightness: Brightness.light,
    useMaterial3: true,
    fontFamily: body,
    scaffoldBackgroundColor: cream,
    colorScheme: const ColorScheme.light(
      primary: ink,
      onPrimary: Colors.white,
      secondary: flame,
      onSecondary: ink,
      surface: cream,
      onSurface: ink,
    ),
    iconTheme: const IconThemeData(color: ink),
    splashFactory: InkRipple.splashFactory,
  );
}

/// A phone on its side: wide, with little height to work with.
bool isOnItsSide(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return size.width > size.height && size.height < 500;
}

/// The orange-to-cream background. It scrolls away with the page and stays
/// orange when someone pulls down past the top. It fills the whole screen, but
/// its child keeps clear of the camera and the bars at the sides, and fades out
/// under the clock as it scrolls.
class HeatBackground extends StatelessWidget {
  final ScrollController controller;
  final Widget child;

  const HeatBackground({super.key, required this.controller, required this.child});

  static const double _depth = 1200;

  @override
  Widget build(BuildContext context) {
    final clock = MediaQuery.paddingOf(context).top;
    return ColoredBox(
      color: Pass.cream,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedBuilder(
              animation: controller, builder: (_, _) => _heat(_scrolled)),
          SafeArea(top: false, bottom: false, child: child),
          if (clock > 0)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: clock + _fade,
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: controller,
                  builder: (_, _) => _behindClock(clock),
                ),
              ),
            ),
        ],
      ),
    );
  }

  static const double _fade = 12;

  double get _scrolled => controller.hasClients
      ? controller.offset.clamp(0.0, _depth).toDouble()
      : 0.0;

  Widget _heat(double scrolled) => Stack(
        children: [
          Positioned(
            top: -scrolled,
            left: 0,
            right: 0,
            height: _depth,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, .217, .467, .717, 1],
                  colors: [
                    Pass.flame,
                    Color(0xFFFF9C45),
                    Color(0xFFFFC48B),
                    Color(0xFFFFE5CA),
                    Pass.cream,
                  ],
                ),
              ),
            ),
          ),
        ],
      );

  /// The same background once more, over whatever scrolls up behind the clock
  /// and the battery, so both stay readable.
  Widget _behindClock(double clock) {
    final scrolled = _scrolled;
    if (scrolled <= 0) return const SizedBox.shrink();
    return Opacity(
      opacity: math.min(1, scrolled / 24),
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) => LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [clock / (clock + _fade), 1],
          colors: const [Colors.black, Colors.transparent],
        ).createShader(bounds),
        child: ColoredBox(color: Pass.cream, child: _heat(scrolled)),
      ),
    );
  }
}

/// The Yes Chef! logo in a black bubble. Its silver and copper need the dark
/// behind them; straight on the orange they disappear.
class LogoBadge extends StatelessWidget {
  final double height;

  const LogoBadge({super.key, required this.height});

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        label: 'Yes Chef!',
        excludeSemantics: true,
        child: Container(
          width: height * .94,
          height: height,
          padding: EdgeInsets.all(height * .09),
          decoration: BoxDecoration(
            color: Pass.ink,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(height * .24),
              topRight: Radius.circular(height * .36),
              bottomRight: Radius.circular(height * .36),
              bottomLeft: Radius.circular(height * .24),
            ),
          ),
          child: Image.asset('assets/Photos/YesChefLogo_badge.png',
              fit: BoxFit.contain, filterQuality: FilterQuality.medium),
        ),
      );
}

/// A paper ticket's torn bottom edge.
class TornEdge extends CustomClipper<Path> {
  const TornEdge();

  @override
  Path getClip(Size size) {
    const depth = 8.0;
    final teeth = math.max(1, (size.width / 16).round());
    final w = size.width / teeth;
    final path = Path()
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height - depth);
    for (var i = teeth; i > 0; i--) {
      path
        ..lineTo(w * (i - .5), size.height)
        ..lineTo(w * (i - 1), size.height - depth);
    }
    return path..close();
  }

  @override
  bool shouldReclip(TornEdge oldClipper) => false;
}

/// The black bubble that holds a recipe's name. Its type is sized to the width
/// it is given, so it ignores the phone's text size and can never overflow.
class NameBubble extends StatelessWidget {
  final String name;

  /// One hundredth of the width the name is sized against.
  final double unit;
  final double maxFactor;
  final bool header;

  const NameBubble({
    super.key,
    required this.name,
    required this.unit,
    this.maxFactor = 14.6,
    this.header = false,
  });

  static (List<String>, double) _fit(String name, double unit, double maxFactor) {
    final lines = evenLines(splitName(name).$1);
    return (lines, math.min(nameFactor(lines), maxFactor) * unit);
  }

  static double heightFor(String name, double unit, double maxFactor) {
    final (lines, size) = _fit(name, unit, maxFactor);
    return lines.length * size + 1.12 * size;
  }

  @override
  Widget build(BuildContext context) {
    final (lines, size) = _fit(name, unit, maxFactor);
    return Semantics(
      header: header,
      label: name,
      excludeSemantics: true,
      child: Container(
        height: heightFor(name, unit, maxFactor),
        padding: EdgeInsets.fromLTRB(size * .55, size * .5, size, size * .62),
        decoration: const BoxDecoration(
          color: Pass.ink,
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(46),
            topRight: Radius.circular(104),
            bottomRight: Radius.circular(96),
            bottomLeft: Radius.circular(46),
          ),
        ),
        // The size above fits nearly every name; a few wide letters shrink a little
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            lines.join('\n'),
            softWrap: false,
            textScaler: TextScaler.noScaling,
            style: Pass.heading(size).copyWith(color: Colors.white, height: 1),
            strutStyle: StrutStyle(
                fontFamily: Pass.display,
                fontSize: size,
                height: 1,
                forceStrutHeight: true),
          ),
        ),
      ),
    );
  }
}

/// "5.5 hr  start to finish, 13 steps", or only the steps when no one has
/// timed the recipe.
class TimeLine extends StatelessWidget {
  final Recipe recipe;
  final double size;
  final String? after;

  const TimeLine({super.key, required this.recipe, this.size = 30, this.after});

  @override
  Widget build(BuildContext context) {
    final minutes = RecipeExtras.minutes(recipe);
    final amount = amountOf(recipe);
    final rest = after ?? (minutes == null ? '' : 'start to finish, $amount');
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.end,
      spacing: 10,
      children: [
        Text(
          minutes == null ? amount : prettyTime(minutes),
          style: Pass.text(size, weight: FontWeight.w800, height: 1.2)
              .copyWith(letterSpacing: -size * .04),
        ),
        if (rest.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text(rest,
                style: Pass.text(size < 28 ? 15 : 17, weight: FontWeight.w500)),
          ),
      ],
    );
  }
}

/// The dish without its background. Recipes that have no cut-out yet show
/// their photo as a round plate.
class DishImage extends StatelessWidget {
  final Recipe recipe;
  final double size;

  const DishImage({super.key, required this.recipe, required this.size});

  @override
  Widget build(BuildContext context) {
    final pixels = (size * MediaQuery.devicePixelRatioOf(context)).round();
    final url = recipe.cutoutUrl ?? '';
    if (url.isEmpty) return _bundled(pixels);
    return CachedNetworkImage(
      imageUrl: url,
      width: size,
      height: size,
      memCacheWidth: math.min(640, pixels),
      fadeInDuration: Duration.zero,
      fadeOutDuration: Duration.zero,
      imageBuilder: (_, image) => _cutout(Image(
        image: image,
        width: size,
        height: size,
        excludeFromSemantics: true,
      )),
      placeholder: (_, _) => _bundled(pixels),
      errorWidget: (_, _, _) => _bundled(pixels),
    );
  }

  // The files leave room around the dish for its shadow
  Widget _cutout(Widget image) => Transform.scale(scale: 1.1, child: image);

  /// The cut-out that came with the app, else the photo as a round plate.
  Widget _bundled(int pixels) {
    final dish = RecipeExtras.dish(recipe);
    if (dish == null) return _plate(pixels);
    return _cutout(Image.asset(
      dish,
      width: size,
      height: size,
      cacheWidth: math.min(640, pixels),
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => _plate(pixels),
    ));
  }

  Widget _plate(int pixels) {
    const blank = ColoredBox(
      color: Color(0xFFFFD3A1),
      child: Center(child: Icon(Icons.restaurant, color: Pass.ink)),
    );
    return SizedBox.square(
      dimension: size,
      child: Center(
        child: Container(
          width: size * .9,
          height: size * .9,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: const Color(0x664A1C00),
                blurRadius: size * .08,
                offset: Offset(0, size * .05),
              ),
            ],
          ),
          child: ClipOval(
            child: recipe.imageUrl.isEmpty
                ? blank
                : CachedNetworkImage(
                    imageUrl: recipe.imageUrl,
                    fit: BoxFit.cover,
                    memCacheWidth: math.min(1200, (pixels * 1.4).round()),
                    placeholder: (_, _) =>
                        const ColoredBox(color: Color(0xFFFFD3A1)),
                    errorWidget: (_, _, _) => blank,
                  ),
          ),
        ),
      ),
    );
  }
}

/// The round button that starts Cook Mode straight from a list.
class CookButton extends StatelessWidget {
  final Recipe recipe;
  final String source;
  final double size;

  const CookButton(
      {super.key, required this.recipe, required this.source, this.size = 58});

  @override
  Widget build(BuildContext context) {
    if (!recipe.hasCookableSteps) return const SizedBox.shrink();
    return Semantics(
      button: true,
      label: 'Start Cook Mode for ${recipe.name}',
      excludeSemantics: true,
      onTap: () => openCookMode(context, recipe, source: source),
      child: Material(
        color: Pass.ink,
        shape: const CircleBorder(),
        elevation: 5,
        shadowColor: const Color(0x887A3500),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openCookMode(context, recipe, source: source),
          child: SizedBox.square(
            dimension: size,
            child: Icon(Icons.mic, color: Pass.ember, size: size * .46),
          ),
        ),
      ),
    );
  }
}

/// The big Start Cook Mode button. It says what this cook costs before anyone
/// taps, which is why there is no pop-up afterwards.
class StartCookMode extends StatelessWidget {
  final Recipe recipe;
  final String source;

  const StartCookMode({super.key, required this.recipe, required this.source});

  String _note(PurchaseService p) {
    final unfinished = CookProgress.of(recipe);
    if (unfinished != null && (p.isPurchased || unfinished.free)) {
      return 'Pick up where you left off';
    }
    if (p.isPurchased) return 'One step at a time, hands-free';
    if (!p.freeUseUsed) return 'Your first cook is free';
    // Live App Store price only; no number if it hasn't loaded.
    final price = p.product?.price;
    return price == null ? 'One-time unlock' : 'Unlock it once for $price';
  }

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Material(
        color: Pass.ink,
        borderRadius: BorderRadius.circular(44),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openCookMode(context, recipe, source: source),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 9, 24, 9),
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 29,
                  backgroundColor: Pass.flame,
                  child: Icon(Icons.mic, color: Pass.ink, size: 28),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Start Cook Mode',
                          style: Pass.text(22,
                              weight: FontWeight.w800,
                              color: Colors.white,
                              height: 1.25)),
                      ListenableBuilder(
                        listenable: Listenable.merge(
                            [PurchaseService.instance, CookProgress.current]),
                        builder: (_, _) => Text(_note(PurchaseService.instance),
                            style: Pass.text(15,
                                weight: FontWeight.w500,
                                color: const Color(0xFFE9DDD2))),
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

/// One recipe in a list: dish, name, time, and the round Cook Mode button.
class RecipeRow extends StatelessWidget {
  final Recipe recipe;
  final String source;

  const RecipeRow({super.key, required this.recipe, required this.source});

  @override
  Widget build(BuildContext context) {
    final timed = RecipeExtras.minutes(recipe) != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white.withValues(alpha: .82),
        borderRadius: BorderRadius.circular(30),
        elevation: 0,
        child: InkWell(
          borderRadius: BorderRadius.circular(30),
          onTap: () => openRecipe(context, recipe),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 14, 8),
            child: Row(
              children: [
                DishImage(recipe: recipe, size: 100),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(splitName(recipe.name).$1,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          semanticsLabel: recipe.name,
                          style: Pass.text(17,
                              weight: FontWeight.w600, height: 1.2)),
                      TimeLine(
                          recipe: recipe,
                          size: 26,
                          after: timed ? amountOf(recipe) : ''),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                CookButton(recipe: recipe, source: source),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

void openRecipe(BuildContext context, Recipe recipe) => Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => RecipeDetailScreen(recipe: recipe)),
    );

/// Lays its child [by] pixels higher, over the widget before it, so tickets
/// can overlap like paper on a spike.
class PullUp extends SingleChildRenderObjectWidget {
  final double by;

  const PullUp({super.key, required this.by, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderPullUp(by);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderPullUp).by = by;
}

class _RenderPullUp extends RenderShiftedBox {
  _RenderPullUp(this._by) : super(null);

  double _by;
  set by(double value) {
    if (value == _by) return;
    _by = value;
    markNeedsLayout();
  }

  Size _sizeFor(Size child, BoxConstraints constraints) => constraints
      .constrain(Size(child.width, math.max(0, child.height - _by)));

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final c = child;
    return c == null
        ? constraints.smallest
        : _sizeFor(c.getDryLayout(constraints), constraints);
  }

  @override
  void performLayout() {
    final c = child;
    if (c == null) {
      size = constraints.smallest;
      return;
    }
    c.layout(constraints, parentUsesSize: true);
    size = _sizeFor(c.size, constraints);
    (c.parentData! as BoxParentData).offset = Offset(0, -_by);
  }
}
