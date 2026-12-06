import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'database.dart';

// --------------------------------------------------
// COLORS
// --------------------------------------------------

const Color recipeOrange = Color(0xFFE45B64);
const Color recipeAmber = Color.fromARGB(255, 255, 159, 165);
const Color recipePanel = Color(0xFFF4F6FB);
const Color recipeChip = Color(0xFFEEF1F8);
const Color recipeText = Color(0xFF1F2430);
const Color recipeMuted = Color(0xFF8A94A6);

// Extra price-comparison images shown for the first four recipes.
const Map<String, String> _recipeExtraImages = {
  '1': 'assets/recipe/Perbezaan Harga Sosej.png',
  '2': 'assets/recipe/Perbezaan Harga Keledek.png',
  '3': 'assets/recipe/Perbezaan Harga Nuget.png',
  '4': 'assets/recipe/Perbezaan Harga Bingsu.png',
};

// --------------------------------------------------
// RECIPE MODEL
// --------------------------------------------------

class Recipe {
  final String id;
  final String name;
  final String description;
  final String emoji;
  final String? image;
  final Color color;
  final List<String> ingredients;
  final List<String> steps;
  final String? servingSize;
  final String? ageSuitability;
  final int? minAgeMonths;
  final int? maxAgeMonths;
  final Map<String, dynamic>? nutrition;
  final List<String> advantages;
  final List<String> tips;
  final List<String> equipment;

  const Recipe({
    required this.id,
    required this.name,
    required this.description,
    required this.emoji,
    this.image,
    required this.color,
    required this.ingredients,
    required this.steps,
    this.servingSize,
    this.ageSuitability,
    this.minAgeMonths,
    this.maxAgeMonths,
    this.nutrition,
    this.advantages = const [],
    this.tips = const [],
    this.equipment = const [],
  });

  // Builds a recipe from a row of the `recipes` table
  // (columns: id, name, recipe_data as JSON text).
  factory Recipe.fromDatabase(Map<String, dynamic> row) {
    final rawData = row['recipe_data'];

    Map<String, dynamic> data = {};

    if (rawData is String && rawData.isNotEmpty) {
      final decoded = jsonDecode(rawData);
      if (decoded is Map) {
        data = Map<String, dynamic>.from(decoded);
      }
    } else if (rawData is Map) {
      data = Map<String, dynamic>.from(rawData);
    }

    // The database columns take priority for the recipe ID and name.
    data['id'] = row['id']?.toString() ?? data['id']?.toString();
    data['name'] = row['name']?.toString() ?? data['name']?.toString();

    List<String> readStringList(dynamic value) {
      if (value is List) {
        return value.map((item) => item.toString()).toList();
      }
      return [];
    }

    int? readInt(dynamic value) {
      if (value is int) return value;
      if (value is num) return value.toInt();
      return int.tryParse(value?.toString() ?? '');
    }

    return Recipe(
      id: data['id']?.toString() ?? '',
      name: data['name']?.toString() ?? 'Untitled Recipe',
      description: data['description']?.toString() ?? '',
      emoji: data['emoji']?.toString() ?? '🍲',
      image: data['image']?.toString(),
      color: const Color(0xFFE8E5FA),
      ingredients: readStringList(data['ingredients']),
      steps: readStringList(data['steps']),
      servingSize: data['yield']?.toString() ?? data['servingSize']?.toString(),
      ageSuitability: data['ageSuitability']?.toString(),
      minAgeMonths: readInt(data['minAgeMonths']),
      maxAgeMonths: readInt(data['maxAgeMonths']),
      nutrition: data['nutrition'] is Map
          ? Map<String, dynamic>.from(data['nutrition'])
          : null,
      advantages: readStringList(data['advantages']),
      tips: readStringList(data['tips']),
      equipment: readStringList(data['equipment']),
    );
  }
}

// --------------------------------------------------
// RECIPES PAGE
// --------------------------------------------------

class RecipesPage extends StatefulWidget {
  final String ownerId;

  // true = show only favourite recipes
  // false = show all recipes
  final bool showFavoritesOnly;

  const RecipesPage({
    super.key,
    required this.ownerId,
    this.showFavoritesOnly = false,
  });

  @override
  State<RecipesPage> createState() => _RecipesPageState();
}

class _RecipesPageState extends State<RecipesPage> {
  String _searchText = '';

  List<Recipe> _recipes = [];
  Set<String> _favourites = {};

  bool _loading = true;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void didUpdateWidget(covariant RecipesPage oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.ownerId != widget.ownerId) {
      _loadData();
    }
  }

  // --------------------------------------------------
  // LOAD RECIPES AND FAVOURITES FROM SQLITE
  // --------------------------------------------------

  Future<void> _loadData() async {
    if (!_loading) {
      setState(() => _loading = true);
    }

    try {
      final recipeRows = await DatabaseHelper.instance.getRecipes();

      // Rows are already ordered by numeric recipe ID.
      final recipes = recipeRows
          .map((row) => Recipe.fromDatabase(Map<String, dynamic>.from(row)))
          .toList();

      final favourites = await DatabaseHelper.instance.getFavourites(
        widget.ownerId,
      );

      if (!mounted) return;

      setState(() {
        _recipes = recipes;
        _favourites = favourites;
        _loading = false;
        _loadError = null;
      });
    } catch (e) {
      debugPrint('Error loading recipes: $e');

      if (!mounted) return;

      setState(() {
        _loading = false;
        _loadError = e.toString();
      });
    }
  }

  // --------------------------------------------------
  // ADD OR REMOVE FAVOURITE USING SQLITE
  // --------------------------------------------------

  Future<void> _toggleFavourite(String recipeId) async {
    final isFavourite = _favourites.contains(recipeId);

    try {
      if (isFavourite) {
        await DatabaseHelper.instance.removeFavourite(
          widget.ownerId,
          recipeId,
        );

        if (!mounted) return;

        setState(() => _favourites.remove(recipeId));

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Resipi dibuang daripada kegemaran.'),
            duration: Duration(seconds: 1),
          ),
        );
      } else {
        await DatabaseHelper.instance.addFavourite(widget.ownerId, recipeId);

        if (!mounted) return;

        setState(() => _favourites.add(recipeId));

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Resipi disimpan ke kegemaran! ♡'),
            duration: Duration(seconds: 1),
          ),
        );
      }
    } catch (e) {
      debugPrint('Error updating favourite: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tidak berjaya mengemas kini kegemaran.')),
      );
    }
  }

  // --------------------------------------------------
  // BUILD PAGE
  // --------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: recipeOrange,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _buildHeader(),
              Expanded(
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(28),
                  ),
                  child: Container(
                    width: double.infinity,
                    color: recipePanel,
                    child: Column(
                      children: [
                        _buildSearchBar(),
                        Expanded(child: _buildRecipeList()),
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

  // --------------------------------------------------
  // HEADER
  // --------------------------------------------------

  Widget _buildHeader() {
    final isFavoritesPage = widget.showFavoritesOnly;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Row(
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: Colors.white,
            child: Icon(
              isFavoritesPage
                  ? Icons.favorite_rounded
                  : Icons.restaurant_menu_rounded,
              color: recipeOrange,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isFavoritesPage ? 'Resipi Kegemaran' : 'Resipi Sihat',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  isFavoritesPage
                      ? 'Koleksi resipi kegemaran anda'
                      : 'Resipi sihat untuk kesihatan anak anda',
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------
  // SEARCH BAR
  // --------------------------------------------------

  Widget _buildSearchBar() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: TextField(
        onChanged: (value) {
          setState(() {
            _searchText = value;
          });
        },
        decoration: InputDecoration(
          hintText: 'Cari resipi atau bahan...',
          hintStyle: const TextStyle(color: recipeMuted, fontSize: 14),
          prefixIcon: const Icon(Icons.search_rounded, color: recipeMuted),
          filled: true,
          fillColor: recipeChip,
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: recipeOrange, width: 1.3),
          ),
        ),
      ),
    );
  }

  // --------------------------------------------------
  // RECIPE LIST + FAVOURITE FILTER
  // --------------------------------------------------

  Widget _buildRecipeList() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: recipeOrange),
      );
    }

    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: recipeMuted, size: 42),
              const SizedBox(height: 12),
              const Text(
                'Tidak dapat memuatkan resipi.',
                textAlign: TextAlign.center,
                style: TextStyle(color: recipeMuted),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: _loadData,
                child: const Text(
                  'Cuba Lagi',
                  style: TextStyle(color: recipeOrange),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_recipes.isEmpty) {
      return const Center(
        child: Text(
          'Tiada resipi tersedia buat masa ini.',
          style: TextStyle(color: recipeMuted),
        ),
      );
    }

    // First filter by favourites if this is the favourite page.
    final favouriteFilteredRecipes = widget.showFavoritesOnly
        ? _recipes.where((recipe) => _favourites.contains(recipe.id)).toList()
        : _recipes;

    // Then apply the search filter.
    final query = _searchText.toLowerCase().trim();

    final filteredRecipes = favouriteFilteredRecipes.where((recipe) {
      return query.isEmpty ||
          recipe.name.toLowerCase().contains(query) ||
          recipe.description.toLowerCase().contains(query) ||
          recipe.ingredients.any(
            (ingredient) => ingredient.toLowerCase().contains(query),
          ) ||
          recipe.advantages.any(
            (advantage) => advantage.toLowerCase().contains(query),
          );
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        Text(
          widget.showFavoritesOnly
              ? '${filteredRecipes.length} resipi kegemaran'
              : '${filteredRecipes.length} resepi',
          style: const TextStyle(color: recipeMuted, fontSize: 13),
        ),
        const SizedBox(height: 12),
        if (filteredRecipes.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 20),
            child: Column(
              children: [
                Icon(
                  widget.showFavoritesOnly
                      ? Icons.favorite_border_rounded
                      : Icons.search_off_rounded,
                  size: 48,
                  color: recipeMuted,
                ),
                const SizedBox(height: 12),
                Text(
                  widget.showFavoritesOnly
                      ? 'Anda belum mempunyai resipi kegemaran. Tekan ikon hati pada resipi untuk menyimpannya ♡'
                      : 'Tiada resipi ditemui. Cuba carian lain ♡',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: recipeMuted,
                    fontSize: 15,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          )
        else
          for (final recipe in filteredRecipes)
            RecipeCard(
              recipe: recipe,
              isFavourite: _favourites.contains(recipe.id),
              onFavouriteTap: () => _toggleFavourite(recipe.id),
            ),
      ],
    );
  }
}
// --------------------------------------------------
// RECIPE IMAGE
// --------------------------------------------------

Widget _buildRecipeImage(
  Recipe recipe, {
  required double width,
  required double height,
}) {
  final imagePath = recipe.image?.trim();

  if (imagePath == null || imagePath.isEmpty) {
    return Container(
      width: width,
      height: height,
      color: recipe.color,
      alignment: Alignment.center,
      child: Text(
        recipe.emoji,
        style: TextStyle(fontSize: height * 0.48),
      ),
    );
  }

  return Image.asset(
    imagePath,
    width: width,
    height: height,
    fit: BoxFit.cover,
    errorBuilder: (context, error, stackTrace) {
      return Container(
        width: width,
        height: height,
        color: recipe.color,
        alignment: Alignment.center,
        child: Text(
          recipe.emoji,
          style: TextStyle(fontSize: height * 0.48),
        ),
      );
    },
  );
}

// --------------------------------------------------
// RECIPE CARD
// --------------------------------------------------

class RecipeCard extends StatelessWidget {
  final Recipe recipe;
  final bool isFavourite;
  final VoidCallback onFavouriteTap;

  const RecipeCard({
    super.key,
    required this.recipe,
    required this.isFavourite,
    required this.onFavouriteTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: recipeChip,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'Resipi #${recipe.id}',
                  style: const TextStyle(
                    color: recipeOrange,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: isFavourite
                    ? 'Buang dari kegemaran'
                    : 'Tambah ke kegemaran',
                onPressed: onFavouriteTap,
                icon: Icon(
                  isFavourite ? Icons.favorite : Icons.favorite_border,
                  color: isFavourite ? Colors.redAccent : recipeMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: _buildRecipeImage(
                  recipe,
                  width: 104,
                  height: 100,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      recipe.name,
                      style: const TextStyle(
                        color: recipeText,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (recipe.description.isNotEmpty)
                      Text(
                        recipe.description,
                        style: const TextStyle(
                          color: recipeMuted,
                          fontSize: 13,
                          height: 1.3,
                        ),
                      ),
                    if (recipe.ageSuitability != null &&
                        recipe.ageSuitability!.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        recipe.ageSuitability!,
                        style: const TextStyle(
                          color: recipeOrange,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: recipeOrange,
                side: const BorderSide(color: recipeAmber),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => RecipeDetailPage(recipe: recipe),
                  ),
                );
              },
              child: const Text(
                'Lihat resipi  →',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// --------------------------------------------------
// RECIPE DETAIL PAGE
// --------------------------------------------------

class RecipeDetailPage extends StatelessWidget {
  final Recipe recipe;

  const RecipeDetailPage({super.key, required this.recipe});

  Widget _heading(String text) {
    return Text(
      text,
      style: const TextStyle(
        color: recipeText,
        fontSize: 21,
        fontWeight: FontWeight.bold,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final extraImage = _recipeExtraImages[recipe.id];

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: recipeOrange,
        body: Column(
          children: [
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 16, 18),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Back',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(
                        Icons.arrow_back_rounded,
                        color: Colors.white,
                        size: 26,
                      ),
                    ),
                    const Expanded(
                      child: Text(
                        'Maklumat Resipi',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 48),
                  ],
                ),
              ),
            ),
            Expanded(
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(28),
                ),
                child: Container(
                  color: recipePanel,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
                    children: [
                      // RECIPE IMAGE / EMOJI
                      Container(
                        height: 190,
                        decoration: BoxDecoration(
                          color: recipe.color,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        alignment: Alignment.center,
                        child: _buildRecipeImage(
                          recipe,
                          width: double.infinity,
                          height: 190,
                        ),
                      ),
                      const SizedBox(height: 18),
                      // RECIPE NAME
                      Text(
                        recipe.name,
                        style: const TextStyle(
                          color: recipeText,
                          fontSize: 25,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),

                      if (recipe.description.isNotEmpty)
                        Text(
                          recipe.description,
                          style: const TextStyle(
                            color: recipeMuted,
                            fontSize: 14,
                            height: 1.4,
                          ),
                        ),

                      // ADDITIONAL INFORMATION
                      if (recipe.servingSize != null ||
                          recipe.ageSuitability != null) ...[
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (recipe.servingSize != null)
                              _InfoChip(
                                icon: Icons.restaurant,
                                text: recipe.servingSize!,
                              ),
                            if (recipe.ageSuitability != null)
                              _InfoChip(
                                icon: Icons.child_care,
                                text: recipe.ageSuitability!,
                              ),
                          ],
                        ),
                      ],

                      // INGREDIENTS
                      const SizedBox(height: 24),
                      _heading('Bahan-bahan'),
                      const SizedBox(height: 12),

                      if (recipe.ingredients.isEmpty)
                        const Text(
                          'Maklumat bahan tidak tersedia.',
                          style: TextStyle(color: recipeMuted),
                        )
                      else
                        ...recipe.ingredients.map(
                          (ingredient) => Padding(
                            padding: const EdgeInsets.only(bottom: 11),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  Icons.check_circle_outline_rounded,
                                  color: recipeOrange,
                                  size: 20,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    ingredient,
                                    style: const TextStyle(
                                      color: recipeText,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                      // PREPARATION STEPS
                      const SizedBox(height: 18),
                      _heading('Mari kita buat!'),
                      const SizedBox(height: 12),

                      if (recipe.steps.isEmpty)
                        const Text(
                          'Langkah penyediaan tidak tersedia.',
                          style: TextStyle(color: recipeMuted),
                        )
                      else
                        ...List.generate(recipe.steps.length, (index) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                CircleAvatar(
                                  radius: 15,
                                  backgroundColor: recipeAmber,
                                  child: Text(
                                    '${index + 1}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.only(top: 5),
                                    child: Text(
                                      recipe.steps[index],
                                      style: const TextStyle(
                                        color: recipeText,
                                        fontSize: 14,
                                        height: 1.35,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),

                      // EQUIPMENT
                      if (recipe.equipment.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _DetailSection(
                          title: 'Peralatan',
                          items: recipe.equipment,
                          icon: Icons.kitchen_outlined,
                        ),
                      ],

                      // ADVANTAGES
                      if (recipe.advantages.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        _DetailSection(
                          title: 'Kebaikan Resipi',
                          items: recipe.advantages,
                          icon: Icons.favorite_border,
                        ),
                      ],

                      // TIPS
                      if (recipe.tips.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        _DetailSection(
                          title: 'Tips Penyediaan',
                          items: recipe.tips,
                          icon: Icons.lightbulb_outline,
                        ),
                      ],

                      // NUTRITION
                      if (recipe.nutrition != null &&
                          recipe.nutrition!.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        _heading('Maklumat Nutrisi'),
                        const SizedBox(height: 10),
                        ...recipe.nutrition!.entries.map(
                          (entry) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    entry.key,
                                    style: const TextStyle(
                                      color: recipeText,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                                Text(
                                  entry.value.toString(),
                                  style: const TextStyle(
                                    color: recipeOrange,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],

                      // EXTRA IMAGE FOR THE FIRST FOUR RECIPES
                      if (extraImage != null) ...[
                        const SizedBox(height: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.asset(
                            extraImage,
                            width: double.infinity,
                            height: 540,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ],

                      const SizedBox(height: 24),
                      const Text(
                        'Nikmati makanan anda! ♡',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: recipeOrange,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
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
    );
  }
}

// --------------------------------------------------
// INFORMATION CHIP
// --------------------------------------------------

class _InfoChip extends StatelessWidget {
  final IconData icon;
  final String text;

  const _InfoChip({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Chip(
      avatar: Icon(icon, size: 16, color: recipeOrange),
      label: Text(text),
      backgroundColor: Colors.white,
      side: BorderSide.none,
      visualDensity: VisualDensity.compact,
      labelStyle: const TextStyle(color: recipeText, fontSize: 12),
    );
  }
}

// --------------------------------------------------
// DETAIL SECTION
// --------------------------------------------------

class _DetailSection extends StatelessWidget {
  final String title;
  final List<String> items;
  final IconData icon;

  const _DetailSection({
    required this.title,
    required this.items,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: recipeText,
            fontSize: 21,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 12),
        ...items.map(
          (item) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: recipeOrange, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    item,
                    style: const TextStyle(
                      color: recipeText,
                      fontSize: 14,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
