import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/recipe_model.dart';
import '../services/home_picks.dart';
import '../services/favorites_service.dart';
import '../services/recipe_extras.dart';
import '../services/recipe_service.dart';
import '../services/recipe_text.dart';
import '../widgets/ad_banner.dart';
import '../widgets/nugget_promo_banner.dart';
import '../widgets/pass_style.dart';
import '../widgets/settings_sheet.dart';

/// Recipes, Search and Saved, with the tabs in a black bar at the bottom.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final FocusNode _searchFocus = FocusNode();
  List<Recipe> _recipes = const [];
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final recipes = await RecipeService.getAllRecipes();
    if (mounted) setState(() => _recipes = recipes);
  }

  void _open(int tab) {
    setState(() => _tab = tab);
    if (tab == 1) {
      _searchFocus.requestFocus();
    } else {
      _searchFocus.unfocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Theme(
      data: Pass.theme,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark,
        child: Scaffold(
          body: Builder(
            builder: (context) => Stack(
              children: [
                IndexedStack(
                  index: _tab,
                  sizing: StackFit.expand,
                  children: [
                    _RecipesTab(
                      recipes: _recipes,
                      onSettings: () => showSettingsSheet(context,
                          onOpenSavedRecipes: () => _open(2)),
                    ),
                    _SearchTab(recipes: _recipes, focusNode: _searchFocus),
                    _SavedTab(recipes: _recipes),
                  ],
                ),
                if (!typing)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: _TabBar(current: _tab, onTap: _open),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TabBar extends StatelessWidget {
  final int current;
  final ValueChanged<int> onTap;

  const _TabBar({required this.current, required this.onTap});

  static const _tabs = [
    (Icons.restaurant_menu, 'Recipes'),
    (Icons.search, 'Search'),
    (Icons.favorite_border, 'Saved'),
  ];

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 14),
        child: Material(
          color: Pass.ink,
          elevation: 10,
          borderRadius: BorderRadius.circular(40),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < _tabs.length; i++)
                  Semantics(
                    button: true,
                    selected: i == current,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(30),
                      onTap: () => onTap(i),
                      child: Container(
                        constraints:
                            const BoxConstraints(minWidth: 82, minHeight: 54),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          color: i == current ? Pass.flame : null,
                          borderRadius: BorderRadius.circular(30),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(_tabs[i].$1,
                                size: 22,
                                color: i == current ? Pass.ink : Colors.white),
                            Text(
                              _tabs[i].$2,
                              style: Pass.text(12.5,
                                  weight: FontWeight.w600,
                                  color:
                                      i == current ? Pass.ink : Colors.white,
                                  height: 1.3),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
}

/// Room under the last row, so the tab bar never covers it.
const double _tabBarSpace = 130;

/// Rows in one column on a phone, two or three on an iPad.
Widget _rows(List<Recipe> recipes, String source) => SliverLayoutBuilder(
      builder: (context, constraints) {
        final columns =
            (constraints.crossAxisExtent / 360).floor().clamp(1, 3).toInt();
        return SliverList.builder(
          itemCount: (recipes.length / columns).ceil(),
          itemBuilder: (context, line) => Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var c = 0; c < columns; c++) ...[
                if (c > 0) const SizedBox(width: 14),
                Expanded(
                  child: line * columns + c < recipes.length
                      ? RecipeRow(
                          recipe: recipes[line * columns + c], source: source)
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        );
      },
    );

// ── Recipes ──────────────────────────────────────────────────────────────────

typedef _Filter = ({String label, bool Function(Recipe) test});

bool _isCategory(Recipe r, String category) => r.category.contains(category);

final List<_Filter> _filters = [
  (label: 'All', test: (r) => true),
  (label: 'No special gear', test: (r) => gearOf(r).isEmpty),
  (
    label: 'Under an hour',
    test: (r) => (RecipeExtras.minutes(r) ?? 9999) < 60
  ),
  (label: 'Mains', test: (r) => _isCategory(r, 'Main')),
  (label: 'Starters', test: (r) => _isCategory(r, 'Starter')),
  (label: 'Cocktails', test: (r) => _isCategory(r, 'Cocktail')),
  (label: 'Sides', test: (r) => _isCategory(r, 'Sides')),
  (label: 'Brunch', test: (r) => _isCategory(r, 'Brunch')),
  (label: 'Desserts', test: (r) => _isCategory(r, 'Dessert')),
  (label: 'Breads', test: (r) => _isCategory(r, 'Bread')),
];

class _RecipesTab extends StatefulWidget {
  final List<Recipe> recipes;
  final VoidCallback onSettings;

  const _RecipesTab({required this.recipes, required this.onSettings});

  @override
  State<_RecipesTab> createState() => _RecipesTabState();
}

class _RecipesTabState extends State<_RecipesTab> {
  final ScrollController _scroll = ScrollController();
  int _filter = 0;
  int _hero = 0;
  List<Recipe> _heroes = const [];
  List<int> _counts = const [];
  List<Recipe> _shown = const [];
  List<Recipe> _menu = const [];

  /// The last chip: one dish from each course, for a whole dinner.
  int get _menuFilter => _filters.length;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void didUpdateWidget(_RecipesTab old) {
    super.didUpdateWidget(old);
    if (old.recipes != widget.recipes) _prepare();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _prepare() {
    final all = widget.recipes;
    // A new mix each time the app opens, from any recipe with a picture
    _heroes = homePicks(
        all
            .where((r) =>
                r.imageUrl.isNotEmpty && r.hasCookableSteps)
            .toList(),
        math.Random());
    _counts = [for (final f in _filters) all.where(f.test).length];
    _menu = _pickMenu();
    _show(_filter);
  }

  List<Recipe> _pickMenu() {
    final menu = <Recipe>[];
    for (final course in const ['Cocktail', 'Bread', 'Starter', 'Main', 'Sides', 'Dessert']) {
      final options =
          widget.recipes.where((r) => _isCategory(r, course)).toList();
      if (options.isNotEmpty) {
        menu.add(options[math.Random().nextInt(options.length)]);
      }
    }
    return menu;
  }

  void _show(int filter) {
    _filter = filter;
    if (filter == _menuFilter) {
      _shown = _menu;
      return;
    }
    final matches = widget.recipes.where(_filters[filter].test);
    _shown = matches.toList();
  }

  @override
  Widget build(BuildContext context) {
    return HeatBackground(
      controller: _scroll,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final side = math.max(20.0, (constraints.maxWidth - 1120) / 2);
          final wide = constraints.maxWidth >= 800 || isOnItsSide(context);
          final small = wide && MediaQuery.sizeOf(context).height < 800;
          final logo = small ? 48.0 : 104.0;
          // On an upright phone it hangs in the free corner beside the dish
          final besideDish = !wide && _heroes.isNotEmpty;
          return CustomScrollView(
            controller: _scroll,
            slivers: [
              SliverToBoxAdapter(
                child: SafeArea(
                  bottom: false,
                  child: Stack(
                    children: [
                      Column(
                        children: [
                          Container(
                            height: small || besideDish ? 54 : logo + 12,
                            padding: EdgeInsets.only(top: 6, right: side - 8),
                            alignment: Alignment.topRight,
                            child: IconButton(
                              icon: const Icon(Icons.settings_outlined),
                              tooltip: 'Settings',
                              onPressed: widget.onSettings,
                            ),
                          ),
                          if (_heroes.isNotEmpty)
                            _heroPages(side, constraints.maxWidth, wide),
                        ],
                      ),
                      Positioned(
                        left: side - 6,
                        top: 6,
                        // Swipes that start on it still turn the dishes
                        child: IgnorePointer(child: LogoBadge(height: logo)),
                      ),
                    ],
                  ),
                ),
              ),
              if (widget.recipes.isNotEmpty)
                SliverToBoxAdapter(child: _filterBar(side)),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 4, side, _tabBarSpace),
                sliver: _rows(_shown, 'home'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _heroPages(double side, double width, bool wide) {
    const factor = 11.4;
    var unit = math.min(width, 820.0) / 100;
    // The photo bubble's width; on a phone it leaves the corner to the logo
    var dish = (width * .68).clamp(236.0, 440.0).toDouble();
    double tallestName() => _heroes.fold<double>(
        0, (h, r) => math.max(h, NameBubble.heightFor(r.name, unit, factor)));
    final onItsSide = isOnItsSide(context);
    if (onItsSide) {
      // Fit it between the row on top (56) and the dots and tab bar (88)
      final edges = MediaQuery.paddingOf(context);
      final room = math.max(
          200.0,
          MediaQuery.sizeOf(context).height -
              edges.top -
              math.max(14.0, edges.bottom) -
              144);
      dish = math.min(width * .42, room / DishImage.heightFor(1));
      unit = math.min(unit, (width - 2 * side - dish) / 80);
      unit *= math.min(1.0, (room - 110) / tallestName());
    }
    final tallest = tallestName();
    if (!wide) {
      // On a short screen the photo gives way, so the name and the Cook
      // button stay above the tab bar
      final edges = MediaQuery.paddingOf(context);
      final room = MediaQuery.sizeOf(context).height -
          edges.top -
          math.max(14.0, edges.bottom) -
          tallest -
          200;
      dish = math.min(dish, math.max(160.0, room / DishImage.heightFor(1)));
    }
    final photo = DishImage.heightFor(dish);
    // On a phone the name bubble laps 46 over the photo's foot
    final height = wide
        ? math.max(photo + 24, tallest + 120)
        : tallest + photo - 46 + 122;
    return Column(
      children: [
        SizedBox(
          height: height,
          child: PageView.builder(
            itemCount: _heroes.length,
            onPageChanged: (i) => setState(() => _hero = i),
            itemBuilder: (context, i) {
              final r = _heroes[i];
              final bubble = NameBubble.heightFor(r.name, unit, factor);
              final caption = Row(
                children: [
                  Expanded(
                    child: TimeLine(
                      recipe: r,
                      after: [
                        if (RecipeExtras.minutes(r) != null) amountOf(r),
                        gearOf(r).isEmpty
                            ? 'no special gear'
                            : 'needs ${gearOf(r).first}',
                      ].join(', '),
                    ),
                  ),
                  const SizedBox(width: 14),
                  CookButton(recipe: r, source: 'home_hero', size: 74),
                ],
              );
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => openRecipe(context, r),
                child: Stack(
                  children: [
                    Positioned(
                      right: wide ? side : 14,
                      bottom: wide ? (height - photo) / 2 : 122 + bubble - 46,
                      child: DishImage(recipe: r, size: dish),
                    ),
                    Positioned(
                      left: side - 6,
                      right: side,
                      bottom: 16, // room for the button's shadow
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          NameBubble(
                              name: r.name, unit: unit, maxFactor: factor),
                          const SizedBox(height: 18),
                          ConstrainedBox(
                            constraints: BoxConstraints(
                                maxWidth: wide ? 420 : double.infinity,
                                minHeight: 74),
                            child: Padding(
                              padding: const EdgeInsets.only(left: 6),
                              child: caption,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < _heroes.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: i == _hero ? 22 : 8,
                height: 8,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  color: i == _hero ? Pass.ink : const Color(0x4017130F),
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _filterBar(double side) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(side, 18, side, 0),
            child: Text('${widget.recipes.length} recipes to choose from',
                style: Pass.heading(24)),
          ),
          SizedBox(
            height: 76,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: side, vertical: 14),
              children: [
                for (var i = 0; i < _filters.length; i++)
                  if (_counts[i] > 0)
                    _Chip(
                      label: _filters[i].label,
                      count: _counts[i],
                      selected: _filter == i,
                      onTap: () => setState(() => _show(i)),
                    ),
                _Chip(
                  label: 'Pick me a dinner',
                  selected: _filter == _menuFilter,
                  onTap: () => setState(() {
                    // Tapping it again picks another one
                    if (_filter == _menuFilter) _menu = _pickMenu();
                    _show(_menuFilter);
                  }),
                ),
              ],
            ),
          ),
        ],
      );
}

class _Chip extends StatelessWidget {
  final String label;
  final int? count;
  final bool selected;
  final VoidCallback onTap;

  const _Chip(
      {required this.label, this.count, this.selected = false, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.white : Pass.ink;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? Pass.ink : Colors.white.withValues(alpha: .86),
          borderRadius: BorderRadius.circular(26),
          child: InkWell(
            borderRadius: BorderRadius.circular(26),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Center(
                child: Text.rich(TextSpan(children: [
                  TextSpan(
                      text: label,
                      style:
                          Pass.text(16, weight: FontWeight.w700, color: color)),
                  if (count != null)
                    TextSpan(
                        text: '  $count',
                        style: Pass.text(15,
                            weight: FontWeight.w500,
                            color: selected ? color : Pass.soft)),
                ])),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Search ───────────────────────────────────────────────────────────────────

class _SearchTab extends StatefulWidget {
  final List<Recipe> recipes;
  final FocusNode focusNode;

  const _SearchTab({required this.recipes, required this.focusNode});

  @override
  State<_SearchTab> createState() => _SearchTabState();
}

class _SearchTabState extends State<_SearchTab> {
  final ScrollController _scroll = ScrollController();
  final TextEditingController _query = TextEditingController();
  List<Recipe> _results = const [];

  @override
  void dispose() {
    _scroll.dispose();
    _query.dispose();
    super.dispose();
  }

  Future<void> _search(String query) async {
    final results = await RecipeService.searchRecipes(query);
    // Something else was typed while this one ran
    if (!mounted || query != _query.text) return;
    setState(() => _results = results);
  }

  void _use(String query) {
    _query.text = query;
    widget.focusNode.unfocus();
    _search(query);
  }

  @override
  Widget build(BuildContext context) {
    final asked = _query.text.trim().isNotEmpty;
    return HeatBackground(
      controller: _scroll,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final side = math.max(20.0, (constraints.maxWidth - 1120) / 2);
          return CustomScrollView(
            controller: _scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverToBoxAdapter(
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(side, 14, side, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Search', style: Pass.heading(36)),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _query,
                          focusNode: widget.focusNode,
                          textInputAction: TextInputAction.search,
                          style: Pass.text(18, weight: FontWeight.w500),
                          onChanged: _search,
                          decoration: InputDecoration(
                            hintText: 'Dish, ingredient, chef or restaurant',
                            hintStyle: Pass.text(16, color: Pass.soft),
                            prefixIcon: const Icon(Icons.search, color: Pass.ink),
                            suffixIcon: asked
                                ? IconButton(
                                    icon: const Icon(Icons.close),
                                    tooltip: 'Clear search',
                                    onPressed: () => setState(() {
                                      _query.clear();
                                      _results = const [];
                                    }),
                                  )
                                : null,
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(30),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                        if (!asked)
                          Padding(
                            padding: const EdgeInsets.only(top: 18),
                            child: Wrap(
                              runSpacing: 10,
                              children: [
                                for (final idea in const ['Chicken', 'Lobster', 'Truffle', 'Chocolate', 'Lemon', 'Sous vide'])
                                  SizedBox(
                                      height: 48,
                                      child: IntrinsicWidth(
                                          child: _Chip(
                                              label: idea,
                                              onTap: () => _use(idea)))),
                              ],
                            ),
                          ),
                        if (asked)
                          Padding(
                            padding: const EdgeInsets.only(top: 18),
                            child: Text(
                              switch (_results.length) {
                                0 => 'Nothing matches “${_query.text.trim()}”. '
                                    'Try an ingredient, like lemon.',
                                1 => '1 recipe',
                                final n => '$n recipes',
                              },
                              style: Pass.text(17, weight: FontWeight.w600),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (asked)
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: side),
                  sliver: _rows(_results, 'search'),
                ),
              if (asked)
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: side),
                  sliver: const SliverToBoxAdapter(
                    child: Column(children: [NuggetPromoBanner(), AdBanner()]),
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: _tabBarSpace)),
            ],
          );
        },
      ),
    );
  }
}

// ── Saved ────────────────────────────────────────────────────────────────────

class _SavedTab extends StatefulWidget {
  final List<Recipe> recipes;

  const _SavedTab({required this.recipes});

  @override
  State<_SavedTab> createState() => _SavedTabState();
}

class _SavedTabState extends State<_SavedTab> {
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HeatBackground(
      controller: _scroll,
      child: ValueListenableBuilder<Set<String>>(
        valueListenable: FavoritesService.favoritesNotifier,
        builder: (context, _, _) => LayoutBuilder(
          builder: (context, constraints) {
            final saved = FavoritesService.filterFavorites(widget.recipes);
            final side = math.max(20.0, (constraints.maxWidth - 1120) / 2);
            return CustomScrollView(
              controller: _scroll,
              slivers: [
                SliverToBoxAdapter(
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(side, 14, side, 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Saved', style: Pass.heading(36)),
                          if (saved.isEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Text(
                                  'Nothing saved yet. Tap the heart on a recipe to keep it here.',
                                  style: Pass.text(17)),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(side, 0, side, _tabBarSpace),
                  sliver: _rows(saved, 'saved'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
