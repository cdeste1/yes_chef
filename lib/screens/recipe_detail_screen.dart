import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:share_plus/share_plus.dart';
import '../models/recipe_model.dart';
import '../services/analytics_service.dart';
import '../services/favorites_service.dart';
import '../services/purchase_service.dart';
import '../services/recipe_export_service.dart';
import '../services/recipe_text.dart';
import '../services/substitution_service.dart';
import '../widgets/ad_banner.dart';
import '../widgets/nugget_promo_banner.dart';
import '../widgets/pass_style.dart';
import '../widgets/save_gate.dart';
import '../widgets/substitution_sheet.dart';
import 'cook_mode_paywall_screen.dart';

/// A recipe: its name in the bubble, the time under it, Start Cook Mode, then
/// a paper ticket for each part. Start Cook Mode stays at the bottom of the
/// screen whenever the big one is out of sight.
class RecipeDetailScreen extends StatefulWidget {
  final Recipe recipe;

  const RecipeDetailScreen({super.key, required this.recipe});

  @override
  State<RecipeDetailScreen> createState() => _RecipeDetailScreenState();
}

class _RecipeDetailScreenState extends State<RecipeDetailScreen> {
  final ScrollController _scroll = ScrollController();
  final GlobalKey _startKey = GlobalKey();
  final ValueNotifier<bool> _startOutOfSight = ValueNotifier(false);
  late final List<RecipePart> _parts = partsOf(widget.recipe);

  /// They start closed, so it's clear how many there are. A single ticket
  /// starts open, because there is nothing to count.
  late int _openTicket = _parts.length == 1 ? 0 : -1;

  Recipe get recipe => widget.recipe;

  /// Based on available width, not device model, so it covers an unfolded
  /// foldable, iPads and phones in landscape.
  static const double _wideBreakpoint = 700;

  @override
  void initState() {
    super.initState();
    AnalyticsService.recipeViewed(recipe.name);
    if (recipe.hasCookableSteps) AnalyticsService.cookModeButtonSeen(recipe.name);
    _scroll.addListener(_watchStart);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Again each time the screen turns, folds or unfolds
    MediaQuery.sizeOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _watchStart());
  }

  @override
  void dispose() {
    _scroll.dispose();
    _startOutOfSight.dispose();
    super.dispose();
  }

  void _watchStart() {
    if (!mounted) return;
    final box = _startKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
    _startOutOfSight.value =
        bottom <= 0 || bottom > MediaQuery.sizeOf(context).height;
  }

  // ── Sharing, copying and PDF ───────────────────────────────────────────────

  void _shareRecipe(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    SharePlus.instance.share(
      ShareParams(
        text: '${recipe.name}\n${recipe.shareUrl}',
        sharePositionOrigin: box != null
            ? box.localToGlobal(Offset.zero) & box.size
            : null,
      ),
    );
  }

  // Copy / PDF export ride on the same one-time unlock as Cook Mode. Free
  // users get the paywall instead; there's no free sample like Cook Mode has.
  Future<bool> _requireUnlock(BuildContext context) async {
    final purchases = PurchaseService.instance;
    if (purchases.isPurchased) return true;
    final unlocked = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const CookModePaywallScreen()),
    );
    return unlocked == true && purchases.isPurchased;
  }

  Future<void> _copyRecipe(BuildContext context) async {
    if (!await _requireUnlock(context) || !context.mounted) return;
    await Clipboard.setData(
      ClipboardData(text: RecipeExportService.toPlainText(recipe)),
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Recipe copied')));
  }

  Future<void> _exportPdf(BuildContext context) async {
    if (!await _requireUnlock(context) || !context.mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    try {
      await RecipeExportService.sharePdf(
        recipe,
        origin: box != null ? box.localToGlobal(Offset.zero) & box.size : null,
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't create the PDF. Try again.")),
      );
    }
  }

  // ── Layout ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Pass.theme,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark,
        child: Scaffold(
          body: Builder(
            builder: (context) => Stack(
              children: [
                HeatBackground(
                  controller: _scroll,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final wide = constraints.maxWidth >= _wideBreakpoint ||
                          isOnItsSide(context);
                      final width = math.min(constraints.maxWidth, 1120.0);
                      return SingleChildScrollView(
                        controller: _scroll,
                        // The dish may reach past the side bars to the edge
                        clipBehavior: Clip.none,
                        child: Center(
                          child: SizedBox(
                            width: width,
                            child: Stack(
                              children: [
                                Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    SizedBox(
                                        height: 56 +
                                            MediaQuery.paddingOf(context).top),
                                    wide
                                        ? _wideHero(width)
                                        : _narrowHero(width),
                                    _tickets(wide),
                                    _details(context),
                                  ],
                                ),
                                // Over the dish, which reaches up behind it
                                SafeArea(
                                    bottom: false, child: _topBar(context)),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                if (recipe.hasCookableSteps) _stickyStart(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _topBar(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.arrow_back_ios_new),
              tooltip: 'Back',
              onPressed: () => Navigator.maybePop(context),
            ),
            const Spacer(),
            ValueListenableBuilder<Set<String>>(
              valueListenable: FavoritesService.favoritesNotifier,
              builder: (context, saved, _) {
                final isSaved = saved.contains(recipe.slug);
                return IconButton(
                  icon: Icon(isSaved ? Icons.favorite : Icons.favorite_border),
                  tooltip: isSaved ? 'Remove from saved recipes' : 'Save recipe',
                  onPressed: () => toggleSaveGated(context, recipe),
                );
              },
            ),
            Builder(
              builder: (context) => IconButton(
                icon: const Icon(Icons.ios_share),
                tooltip: 'Share recipe',
                onPressed: () => _shareRecipe(context),
              ),
            ),
            Builder(
              builder: (context) => PopupMenuButton<String>(
                tooltip: 'Copy or save as PDF',
                onSelected: (v) =>
                    v == 'pdf' ? _exportPdf(context) : _copyRecipe(context),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'pdf', child: Text('Save as PDF')),
                  PopupMenuItem(value: 'copy', child: Text('Copy recipe text')),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _narrowHero(double width) {
    final unit = math.min(width, 640.0) / 100;
    final dish = math.min(width * .92, 460.0);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          top: -46,
          right: -44,
          child: Transform.rotate(
              angle: -4 * math.pi / 180,
              child: DishImage(recipe: recipe, size: dish)),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(14, dish - 146, 20, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NameBubble(name: recipe.name, unit: unit, header: true),
              Padding(
                padding: const EdgeInsets.only(left: 6, top: 16),
                child: _intro(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _wideHero(double width) {
    final dish = math.min(width * (isOnItsSide(context) ? .42 : .5), 600.0);
    // Keeps the longest name beside the dish
    final unit = math.min(6.4, (width - 40 - dish) / 80);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NameBubble(
                  name: recipe.name,
                  unit: unit,
                  header: true,
                ),
                Padding(
                    padding: const EdgeInsets.only(left: 6, top: 16),
                    child: _intro()),
              ],
            ),
          ),
          Transform.rotate(
              angle: -4 * math.pi / 180,
              child: DishImage(recipe: recipe, size: dish)),
        ],
      ),
    );
  }

  Widget _intro() {
    final rest = splitName(recipe.name).$2;
    final gear = gearOf(recipe);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (rest.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(rest, style: Pass.text(18, weight: FontWeight.w600, height: 1.3)),
          ),
        TimeLine(recipe: recipe),
        if (recipe.description.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(tidy(recipe.description), style: Pass.text(17)),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            [
              if (recipe.yieldInfo.isNotEmpty) recipe.yieldInfo,
              gear.isEmpty ? 'No special gear' : 'Needs ${gear.join(' and ')}',
            ].map((s) => '$s.').join(' '),
            style: Pass.text(16, weight: FontWeight.w700),
          ),
        ),
        if (recipe.hasCookableSteps)
          Padding(
            key: _startKey,
            padding: const EdgeInsets.only(top: 20),
            child: StartCookMode(recipe: recipe, source: 'hero'),
          ),
      ],
    );
  }

  Widget _stickyStart() => ValueListenableBuilder<bool>(
        valueListenable: _startOutOfSight,
        builder: (context, show, child) => show
            ? Positioned(left: 0, right: 0, bottom: 0, child: child!)
            : const SizedBox.shrink(),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0, .46],
              colors: [Color(0x00FFF6EC), Pass.cream],
            ),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: isOnItsSide(context)
                  ? const EdgeInsets.fromLTRB(20, 14, 20, 4)
                  : const EdgeInsets.fromLTRB(20, 26, 20, 12),
              child: Center(
                heightFactor: 1,
                child: StartCookMode(recipe: recipe, source: 'sticky'),
              ),
            ),
          ),
        ),
      );

  // ── Tickets ────────────────────────────────────────────────────────────────

  Widget _tickets(bool wide) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 24, 14, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 18),
              child: Semantics(
                  header: true,
                  child: Text(ticketsTitle(recipe), style: Pass.heading(36))),
            ),
            for (var i = 0; i < _parts.length; i++)
              PullUp(
                by: i == 0 ? 0 : 20,
                child: _Ticket(
                  part: _parts[i],
                  number: i + 1,
                  color: Pass.ticket(i, _parts.length),
                  isOpen: _openTicket == i,
                  wide: wide,
                  onTap: () =>
                      setState(() => _openTicket = _openTicket == i ? -1 : i),
                ),
              ),
          ],
        ),
      );

  // ── Everything after the tickets ───────────────────────────────────────────

  Widget _details(BuildContext context) {
    final credit = [
      if (recipe.source.trim().isNotEmpty)
        recipe.source.trim().replaceRange(
            0, 1, recipe.source.trim().substring(0, 1).toUpperCase()),
      if (recipe.chef.trim().isNotEmpty) 'Inspiring chef: ${recipe.chef.trim()}',
    ].join('. ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 26, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (recipe.headnote.isNotEmpty)
            _card('The part that matters',
                [Text(recipe.headnote, style: Pass.text(16))]),
          if (recipe.winePairings.isNotEmpty)
            _card('To drink', [for (final w in recipe.winePairings) _wine(w)]),
          if (recipe.specialtools.isNotEmpty) ..._gear(),
          if (credit.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 16),
              child: Text('$credit.', style: Pass.text(15)),
            ),
          // Ad banner + house ad: once per recipe page, not per sub-recipe
          const NuggetPromoBanner(),
          const AdBanner(),
          const RecipeDisclaimer(),
          // Room for the button that stays at the bottom
          SizedBox(height: 110 + MediaQuery.paddingOf(context).bottom),
        ],
      ),
    );
  }

  Widget _card(String title, List<Widget> children) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 18),
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .82),
          borderRadius: BorderRadius.circular(30),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Pass.heading(24)),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      );

  Widget _wine(WinePairing w) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(w.name, style: Pass.text(16, weight: FontWeight.w700)),
            if (w.notes.isNotEmpty) Text(w.notes, style: Pass.text(16)),
            if (w.link.isNotEmpty)
              _ShopButton(
                  label: 'Shop this wine', item: w.name, link: w.link),
          ],
        ),
      );

  List<Widget> _gear() => [
        Text('Gear', style: Pass.heading(34)),
        const SizedBox(height: 6),
        if (recipe.specialtools.any((t) => t.link.isNotEmpty))
          Text(
            '“Shop” links can pay Yes Chef a commission, at no extra cost to you.',
            style: Pass.text(15),
          ),
        const SizedBox(height: 10),
        for (final tool in recipe.specialtools)
          Container(
            constraints: const BoxConstraints(minHeight: 58),
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(18, 6, 8, 6),
            decoration: BoxDecoration(
                color: Colors.white, borderRadius: BorderRadius.circular(22)),
            child: Row(
              children: [
                Expanded(
                    child: Text(tool.item,
                        style: Pass.text(16,
                            weight: FontWeight.w600, height: 1.3))),
                if (tool.link.isNotEmpty)
                  _ShopButton(
                    label: 'Shop',
                    item: tool.item,
                    link: tool.link,
                    onOpened: () =>
                        AnalyticsService.specialtyItemTapped(tool.item),
                  ),
              ],
            ),
          ),
      ];
}

/// One part of the dish on its own piece of paper. Tap it to see what it
/// needs and how to make it.
class _Ticket extends StatelessWidget {
  final RecipePart part;
  final int number;
  final Color color;
  final bool isOpen;
  final bool wide;
  final VoidCallback onTap;

  const _Ticket({
    required this.part,
    required this.number,
    required this.color,
    required this.isOpen,
    required this.wide,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    // Open tickets hang nearly straight, or long ones would drift sideways
    final tilt = isOpen ? -.15 : (number.isOdd ? -.5 : .6);
    return Transform.rotate(
      angle: tilt * math.pi / 180,
      child: PhysicalShape(
        clipper: const TornEdge(),
        color: color,
        elevation: 5,
        shadowColor: const Color(0x887A3500),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                button: true,
                expanded: isOpen,
                child: InkWell(
                  onTap: onTap,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 18, 14, 18),
                    child: Row(
                      children: [
                        SizedBox(
                            width: 46,
                            child: Text('$number', style: Pass.heading(40))),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(part.title,
                                  style: Pass.text(20,
                                      weight: FontWeight.w800, height: 1.15)),
                              Text(
                                  '${part.steps.length} ${part.steps.length == 1 ? 'step' : 'steps'}',
                                  style:
                                      Pass.text(15, weight: FontWeight.w500)),
                            ],
                          ),
                        ),
                        Icon(isOpen
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down),
                      ],
                    ),
                  ),
                ),
              ),
              if (isOpen) _contents(context),
              const SizedBox(height: 26),
            ],
          ),
        ),
      ),
    );
  }

  Widget _contents(BuildContext context) {
    final need = [
      Text('You need', style: Pass.text(16, weight: FontWeight.w700)),
      for (final ing in part.ingredients) _IngredientRow(ingredient: ing),
      const SizedBox(height: 16),
    ];
    final steps = [
      Text('Do this', style: Pass.text(16, weight: FontWeight.w700)),
      for (var i = 0; i < part.steps.length; i++)
        _ruled(
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                  width: 30,
                  child: Text('${i + 1}',
                      style: Pass.text(16, weight: FontWeight.w800))),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(stepSpan(part.steps[i].instruction, Pass.text(16))),
                    if (part.steps[i].note.isNotEmpty)
                      Text(part.steps[i].note,
                          style: Pass.text(15, color: Pass.soft)),
                  ],
                ),
              ),
            ],
          ),
          10,
        ),
    ];
    Widget column(List<Widget> children) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 18),
      padding: const EdgeInsets.only(top: 14),
      decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Pass.ink, width: 2))),
      child: wide && part.ingredients.isNotEmpty
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 10, child: column(need)),
                const SizedBox(width: 40),
                Expanded(flex: 17, child: column(steps)),
              ],
            )
          : column([if (part.ingredients.isNotEmpty) ...need, ...steps]),
    );
  }
}

Widget _ruled(Widget child, double padding) => Container(
      padding: EdgeInsets.symmetric(vertical: padding),
      decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Color(0x2617130F)))),
      child: child,
    );

/// A step with its times and temperatures in bold.
TextSpan stepSpan(String text, TextStyle style) {
  final bold = style.copyWith(fontWeight: FontWeight.w800);
  final spans = <TextSpan>[];
  var at = 0;
  for (final (start, end) in boldRanges(text)) {
    if (start > at) spans.add(TextSpan(text: text.substring(at, start)));
    spans.add(TextSpan(text: text.substring(start, end), style: bold));
    at = end;
  }
  if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
  return TextSpan(style: style, children: spans);
}

/// One ingredient. If a curated swap exists, it shows a small swap icon and
/// opens the swap ideas on tap.
class _IngredientRow extends StatelessWidget {
  final Ingredient ingredient;

  const _IngredientRow({required this.ingredient});

  @override
  Widget build(BuildContext context) {
    final entry = SubstitutionService.lookup(ingredient.item);
    final row = _ruled(
      Row(
        children: [
          Expanded(child: Text.rich(ingredientSpan(ingredient, Pass.text(16, height: 1.35)))),
          if (entry != null)
            const Padding(
              padding: EdgeInsets.only(left: 8),
              child: Icon(Icons.swap_horiz, size: 22, semanticLabel: 'See swaps'),
            ),
        ],
      ),
      8,
    );
    if (entry == null) return row;
    return InkWell(
      onTap: () => showSubstitutionSheet(context, ingredient, entry),
      child: row,
    );
  }
}

/// "1 cup Half & Half, note", with the amount in bold.
TextSpan ingredientSpan(Ingredient ing, TextStyle style) => TextSpan(
      style: style,
      children: [
        if (ing.quantity.isNotEmpty)
          TextSpan(
              text: '${tidy(ing.quantity)} ',
              style: style.copyWith(fontWeight: FontWeight.w700)),
        TextSpan(text: ing.item),
        if (ing.note.isNotEmpty)
          TextSpan(
              text: ', ${tidy(ing.note)}',
              style: style.copyWith(color: Pass.soft)),
      ],
    );

class _ShopButton extends StatelessWidget {
  final String label;
  final String item;
  final String link;
  final VoidCallback? onOpened;

  const _ShopButton(
      {required this.label, required this.item, required this.link, this.onOpened});

  @override
  Widget build(BuildContext context) => Semantics(
        label: label == 'Shop' ? 'Shop for $item' : null,
        excludeSemantics: label == 'Shop',
        button: true,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Pass.ink,
            foregroundColor: Colors.white,
            minimumSize: const Size(64, 46),
            textStyle: Pass.text(15, weight: FontWeight.w700),
          ),
          onPressed: () async {
            onOpened?.call();
            final uri = Uri.parse(link);
            if (await canLaunchUrl(uri)) {
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            }
          },
          child: Text(label),
        ),
      );
}

//
// === Collapsible Disclaimer Widget ===
//
class RecipeDisclaimer extends StatelessWidget {
  const RecipeDisclaimer({super.key});

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        iconColor: Pass.soft,
        collapsedIconColor: Pass.soft,
        title: Text(
          "More info",
          style: TextStyle(
            fontSize: 14,
            color: Pass.soft,
            fontWeight: FontWeight.w500,
          ),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12.0),
            child: Text(
              "Disclaimer:\n"
              "The information and recipes provided within this application are intended for "
              "general informational and personal use only. Yes Chef makes no guarantees "
              "regarding accuracy, ingredient safety, or cooking outcomes. Users are responsible "
              "for checking allergen information, food safety temperatures, and proper handling "
              "of all ingredients. By using this app, you acknowledge that Yes Chef and its "
              "contributors are not liable for any adverse reactions, injuries, or results "
              "that may occur.",
              style: TextStyle(
                fontSize: 12,
                color: Pass.soft,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
