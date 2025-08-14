// all_recipes.dart
import 'package:flutter/material.dart';
import 'package:waste_less_chef/recipe_details.dart';
import 'package:waste_less_chef/sidebar.dart';
import 'package:waste_less_chef/bottom_bar.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:waste_less_chef/session_manager.dart';
import 'string_utils.dart';

class AllRecipes extends StatefulWidget {
  final List<Map<String, dynamic>> recipes;
  final List<Map<String, dynamic>> originalSelectedItems;
  final List<String> searchTermsForFilter;

  const AllRecipes({
    super.key,
    required this.recipes,
    required this.originalSelectedItems,
    required this.searchTermsForFilter,
  });

  @override
  State<AllRecipes> createState() => _AllRecipesState();
}

class _AllRecipesState extends State<AllRecipes> {
  String? _dietaryFilter;
  final Map<int, bool> _favoriteStatusMap = {};
  final Map<int, bool> _isLoadingFavorite = {};

  @override
  void initState() {
    super.initState();
    dotenv.load(fileName: ".env");
    _initializeFavoriteStatus();
  }

  void _initializeFavoriteStatus() {
    for (var recipe in widget.recipes) {
      final recipeId = int.tryParse(recipe['RecipeID'].toString()) ?? 0;
      if (recipeId > 0) {
        _favoriteStatusMap[recipeId] = false;
        _isLoadingFavorite[recipeId] = true;
        _fetchRecipeFavoriteStatus(recipeId);
      }
    }
  }

  Future<void> _fetchRecipeFavoriteStatus(int recipeId) async {
    final userId = SessionManager.getUserId();
    if (userId == null) {
      if(mounted) setState(() => _isLoadingFavorite[recipeId] = false);
      return;
    }
    if(mounted) setState(() => _isLoadingFavorite[recipeId] = true);
    try {
      String? serverIp = dotenv.env['ENVIRONMENT'] == 'dev'
          ? dotenv.env['DB_HOST_EMU']
          : dotenv.env['DB_HOST_IP'];
      String url = "http://$serverIp/waste_less_chef/get_recipe_status.php?user_id=$userId&recipe_id=$recipeId";
      final response = await http.get(Uri.parse(url));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (mounted && data['status'] == 'success' && data['data'] != null) {
          setState(() {
            _favoriteStatusMap[recipeId] = data['data']['is_favorite'] == true;
          });
        }
      }
    } catch (e) {
      // suppress errors
    } finally {
      if(mounted) setState(() => _isLoadingFavorite[recipeId] = false);
    }
  }

  Future<void> _toggleFavorite(int recipeId) async {
    final userId = SessionManager.getUserId();
    if (userId == null) return;

    final bool oldStatus = _favoriteStatusMap[recipeId] ?? false;
    if (mounted) setState(() => _favoriteStatusMap[recipeId] = !oldStatus);

    try {
      String? serverIp = dotenv.env['ENVIRONMENT'] == 'dev'
          ? dotenv.env['DB_HOST_EMU']
          : dotenv.env['DB_HOST_IP'];
      String url = "http://$serverIp/waste_less_chef/update_recipe_status.php";
      final response = await http.post(
        Uri.parse(url),
        body: {
          'user_id': userId.toString(),
          'recipe_id': recipeId.toString(),
          'status': 'Favourite',
        },
      );
      if (response.statusCode != 200) {
        // Revert on failure
        if (mounted) setState(() => _favoriteStatusMap[recipeId] = oldStatus);
      } else {
        final data = json.decode(response.body);
        if (data['status'] != 'success') {
          if (mounted) setState(() => _favoriteStatusMap[recipeId] = oldStatus);
        }
      }
    } catch (e) {
      if (mounted) setState(() => _favoriteStatusMap[recipeId] = oldStatus);
    }
  }

  // ############ CORRECTED CODE BLOCK ############
  List<Map<String, dynamic>> get _filteredRecipes {
    if (_dietaryFilter == null) return widget.recipes;

    return widget.recipes.where((recipe) {
      final dietaryInfo = recipe['DietaryInfo']?.toString().toLowerCase();

      // Define a clear condition for what makes a recipe "Vegetarian".
      // It must contain "vegetarian" but NOT "non-vegetarian".
      // This correctly handles cases like "Non-Vegetarian", which would otherwise match.
      final bool isStrictlyVegetarian = (dietaryInfo?.contains('vegetarian') ?? false) &&
          !(dietaryInfo?.contains('non-vegetarian') ?? false);

      if (_dietaryFilter == 'Vegetarian') {
        return isStrictlyVegetarian;
      }

      if (_dietaryFilter == 'Non-Vegetarian') {
        // A recipe is "Non-Vegetarian" if it is NOT "Strictly Vegetarian".
        // This correctly includes recipes that are explicitly "Non-Vegetarian"
        // and those with null/undefined dietary info.
        return !isStrictlyVegetarian;
      }

      return true; // Should not happen, but safe to include.
    }).toList();
  }
  // ############ END OF CORRECTION ############

  void _onRecipeDetailsPop() {
    _initializeFavoriteStatus();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      drawer: Sidebar(),
      appBar: AppBar(
        backgroundColor: const Color(0xFF5A8F7B),
        title: const Text('ALL RECIPES', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white)),
        leading: IconButton(icon: const Icon(Icons.arrow_back, color: Colors.white), onPressed: () => Navigator.pop(context)),
      ),
      body: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.all(16.0), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Filter by Dietary Preference:', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [_buildCategoryChip('Vegetarian'), _buildCategoryChip('Non-Vegetarian')]),
        ])),
        const Divider(),
        if (_filteredRecipes.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 16.0),
            child: Text('${_filteredRecipes.length} Recipe${_filteredRecipes.length == 1 ? '' : 's'} Found', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          ),
          ..._filteredRecipes.map((recipe) => _buildRecipeCard(recipe)),
        ] else Center(child: Padding(padding: const EdgeInsets.all(32.0), child: Text('No recipes found for the selected criteria.', textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)))),
      ])),
      bottomNavigationBar: BottomBar(),
    );
  }

  Widget _buildCategoryChip(String category) {
    final isSelected = _dietaryFilter == category;
    return FilterChip(
      label: Text(category), selected: isSelected, onSelected: (selected) => setState(() => _dietaryFilter = selected ? category : null),
      backgroundColor: isSelected ? Colors.green[100] : Colors.grey[200], selectedColor: Colors.green[300],
      labelStyle: TextStyle(color: isSelected ? Colors.white : Colors.black87), checkmarkColor: Colors.white,
    );
  }

  Widget _buildRecipeCard(Map<String, dynamic> recipe) {
    final recipeId = int.tryParse(recipe['RecipeID'].toString()) ?? 0;
    final isFavorite = _favoriteStatusMap[recipeId] ?? false;
    final isLoadingFav = _isLoadingFavorite[recipeId] ?? false;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0), elevation: 2, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (context) => RecipeDetailsScreen(
          recipe: {...recipe, 'RecipeID': recipeId, 'selected_food_names': widget.originalSelectedItems.map((item) => item['Name'] as String).toList()},
          onStatusUpdated: _onRecipeDetailsPop,
        ))).then((_) => _onRecipeDetailsPop()),
        child: Padding(padding: const EdgeInsets.all(12.0), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Stack(children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (recipe['image_url'] != null && (recipe['image_url'] as String).isNotEmpty)
                ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.network(recipe['image_url'], width: 80, height: 80, fit: BoxFit.cover, errorBuilder: (c, e, s) => Container(width: 80, height: 80, decoration: BoxDecoration(color: Colors.grey[200], borderRadius: BorderRadius.circular(8)), child: Icon(Icons.restaurant_menu, color: Colors.grey[400], size: 40))))
              else Container(width: 80, height: 80, decoration: BoxDecoration(color: Colors.grey[200], borderRadius: BorderRadius.circular(8)), child: Icon(Icons.restaurant_menu, color: Colors.grey[400], size: 40)),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text((recipe['Recipe_Name'] as String?)?.toTitleCase() ?? 'Unnamed Recipe', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold), maxLines: 2, overflow: TextOverflow.ellipsis),
                if (recipe['CuisineType'] != null && (recipe['CuisineType'] as String).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4.0), child: Text(recipe['CuisineType'], style: TextStyle(fontSize: 13, color: Colors.grey[700]))),
                if (recipe['DietaryInfo'] != null && (recipe['DietaryInfo'] as String).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4.0), child: Text(recipe['DietaryInfo'], style: TextStyle(fontSize: 12, color: Colors.green[800], fontStyle: FontStyle.italic))),
              ])),
            ]),
            Positioned(top: 0, right: 0, child: isLoadingFav
                ? Container(padding: const EdgeInsets.all(5), decoration: BoxDecoration(color: Colors.black.withOpacity(0.5), shape: BoxShape.circle), child: const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)))
                : GestureDetector(onTap: () => _toggleFavorite(recipeId), child: Container(padding: const EdgeInsets.all(5), decoration: BoxDecoration(color: Colors.black.withOpacity(0.5), shape: BoxShape.circle), child: Icon(isFavorite ? Icons.favorite : Icons.favorite_border, color: isFavorite ? Colors.redAccent : Colors.white, size: 18))),
            ),
          ]),
        ])),
      ),
    );
  }
}