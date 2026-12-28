class Recipe {
  final String name;
  final String source;
  final String chef;
  final String imageUrl;
  final String yieldInfo;
  final String description;
  /// Why the dish works; shown on the recipe page as "The part that matters".
  final String headnote;
  final String category;
  final String keywords;
  final List<WinePairing> winePairings;
  final List<Ingredient> ingredients;
  final List<SpecialTools> specialtools;
  final List<StepItem> steps;
  final List<Recipe> subRecipes;
  /// Website URL slug from recipes.json (accents turned into plain letters,
  /// e.g. "corn-creme-brulee"). Empty for older recipes.json files.
  final String webSlug;
  /// Start to finish, from "total_minutes" in the recipe data, so it can be
  /// changed in the portal without a new build. 0 means "show no time", and
  /// null means the data doesn't say. Read it through RecipeExtras.minutes.
  final int? totalMinutes;
  /// The dish with no background, from "cutoutUrl" in the recipe data, so it
  /// can be changed in the portal without a new build. Empty means "show the
  /// photo", and null means the data doesn't say.
  final String? cutoutUrl;

  Recipe({
    required this.name,
    required this.source,
    required this.chef,
    required this.imageUrl,
    required this.yieldInfo,
    required this.description,
    required this.category,
    required this.keywords,
    required this.winePairings,
    required this.ingredients,
    required this.specialtools,
    required this.steps,
    required this.subRecipes,
    this.webSlug = '',
    this.headnote = '',
    this.totalMinutes,
    this.cutoutUrl,
  });

  factory Recipe.fromJson(Map<String, dynamic> json) {
    // Anything but a number is ignored, so one bad entry can't stop the list
    final minutes = json['total_minutes'];
    final cutout = json['cutoutUrl'];
    return Recipe(
      name: json['name'] ?? '',
      source: json['source'] ?? '',
      chef: json['chef'] ?? '',
      imageUrl: json['imageUrl'] ?? '',
      yieldInfo: json['yield'] ?? '',
      description: json['description'] ?? '',
      category: json['category'] ?? '',
      keywords: json['keywords'] ??'',
      winePairings: (json["winePairings"] as List<dynamic>? ?? [])
          .map((w) => WinePairing.fromJson(w))
          .toList(),
      ingredients: (json['ingredients'] as List<dynamic>? ?? [])
          .map((i) => Ingredient.fromJson(i))
          .toList(),
      specialtools: (json['specialtools'] as List<dynamic>? ?? [])
          .map((e) => SpecialTools.fromJson(e))
          .toList(),
      steps: (json['steps'] as List<dynamic>? ?? [])
          .map((s) => StepItem.fromJson(s))
          .toList(),
      subRecipes: (json['sub_recipes'] as List<dynamic>? ?? [])
          .map((s) => Recipe.fromJson(s))
          .toList(),
      webSlug: json['slug'] ?? '',
      headnote: json['headnote'] ?? '',
      totalMinutes: minutes is num ? minutes.round() : null,
      cutoutUrl: cutout is String ? cutout.trim() : null,
    );
  }

  bool get hasCookableSteps =>
      steps.isNotEmpty || subRecipes.any((sub) => sub.steps.isNotEmpty);

  /// Stable ID that favorites are saved under. This is the OLD URL rule
  /// (accented letters become hyphens). Don't change it, or saved favorites
  /// for recipes like "Corn Crème Brûlée" would disappear. For links, use
  /// [urlSlug].
  String get slug {
    final replaced = name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
    return replaced.replaceAll(RegExp(r'^-+|-+$'), '');
  }

  /// The recipe's website URL slug (tools/slugs.py). Falls back to [slug],
  /// whose old URL still redirects to the new one.
  String get urlSlug => webSlug.isNotEmpty ? webSlug : slug;

  String get shareUrl => 'https://tryyeschef.app/recipes/$urlSlug/';
}

class Ingredient {
  final String item;
  final String quantity;
  final String note;

  Ingredient({
    required this.item,
    this.quantity = '',
    this.note = '',
  });

  factory Ingredient.fromJson(Map<String, dynamic> json) {
    return Ingredient(
      item: json['item'] ?? '',
      quantity: json['quantity'] ?? '',
      note: json['note'] ?? '',
    );
  }
}

class SpecialTools {
  final String item;
  final String link;

  SpecialTools({
    required this.item,
    required this.link,
  });

  factory SpecialTools.fromJson(Map<String, dynamic> json) {
    return SpecialTools(
      item: json['item'] ?? '',
      link: json['link'] ?? '',
    );
  }
}

class StepItem {
  final int number;
  final String instruction;
  final int? durationSeconds;
  /// A tip printed under the step, such as "Don't make lots of bubbles".
  final String note;

  StepItem({
    required this.number,
    required this.instruction,
    this.durationSeconds,
    this.note = '',
  });

  factory StepItem.fromJson(Map<String, dynamic> json) {
    return StepItem(
      number: json['number'] ?? 0,
      instruction: json['instruction'] ?? '',
      durationSeconds: (json['duration_seconds'] as num?)?.toInt(),
      note: json['note'] ?? '',
    );
  }
}

class WinePairing {
  final String name;
  final String notes;
  final String link;

  WinePairing({required this.name, required this.notes, this.link = ''});

  factory WinePairing.fromJson(Map<String, dynamic> json) {
    return WinePairing(
      name: json["name"] ?? "",
      notes: json["notes"] ?? "",
      link: json["link"] ?? "",
    );
  }
}


