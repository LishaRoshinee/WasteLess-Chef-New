// favorite_recipes_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

import 'package:waste_less_chef/bottom_bar.dart';
import 'package:waste_less_chef/favourite_details.dart'; // UPDATED import
import 'package:waste_less_chef/home.dart';
import 'package:waste_less_chef/session_manager.dart';
import 'package:waste_less_chef/sidebar.dart';
import 'package:waste_less_chef/string_utils.dart';

class FavoriteRecipesScreen extends StatefulWidget {
  const FavoriteRecipesScreen({super.key});

  @override
  State<FavoriteRecipesScreen> createState() => _FavoriteRecipesScreenState();
}

class _FavoriteRecipesScreenState extends State<FavoriteRecipesScreen> {
  List<Map<String, dynamic>> _favoriteRecipes = [];
  bool _isLoading = true;
  String _message = '';

  @override
  void initState() {
    super.initState();
    _loadEnvAndFetchFavorites();
  }

  Future<void> _loadEnvAndFetchFavorites() async {
    await dotenv.load(fileName: ".env").catchError((e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _message = "Error loading configuration.";
        });
      }
      return;
    });
    _fetchFavoriteRecipes();
  }

  Future<void> _fetchFavoriteRecipes() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _message = '';
    });

    final userId = SessionManager.getUserId();
    if (userId == null) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _message = 'Please log in to see your favorite recipes.';
        });
      }
      return;
    }

    try {
      String? serverIp = dotenv.env['ENVIRONMENT'] == 'dev'
          ? dotenv.env['DB_HOST_EMU']
          : dotenv.env['DB_HOST_IP'];
      if (serverIp == null) {
        throw Exception('Server IP not configured.');
      }

      final url = Uri.parse("http://$serverIp/waste_less_chef/get_favorite_recipes.php?user_id=$userId");
      final response = await http.get(url);

      if (!mounted) return;

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['status'] == 'success' && data['data'] != null) {
          final List<dynamic> recipesData = data['data'];
          setState(() {
            _favoriteRecipes = recipesData.map((item) => Map<String, dynamic>.from(item)).toList();
            _isLoading = false;
            if (_favoriteRecipes.isEmpty) {
              _message = data['message'] ?? 'You have no favorite recipes yet.';
            }
          });
        } else {
          setState(() {
            _isLoading = false;
            _favoriteRecipes = [];
            _message = data['message'] ?? 'You have no favorite recipes yet.';
          });
        }
      } else {
        throw Exception('Failed to load favorite recipes. Status: ${response.statusCode}');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _message = 'Error: $e';
        });
      }
    }
  }

  Future<void> _unfavoriteRecipe(int recipeId) async {
    final userId = SessionManager.getUserId();
    if (userId == null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('User not logged in.')));
      return;
    }

    final int removedRecipeIndex = _favoriteRecipes.indexWhere((r) => int.tryParse(r['RecipeID'].toString()) == recipeId);
    Map<String, dynamic>? removedRecipeData;
    if (removedRecipeIndex != -1) {
      removedRecipeData = _favoriteRecipes[removedRecipeIndex];
      if (mounted) {
        setState(() {
          _favoriteRecipes.removeAt(removedRecipeIndex);
          if(_favoriteRecipes.isEmpty) _message = 'You have no favorite recipes yet.';
        });
      }
    }

    try {
      String? serverIp = dotenv.env['ENVIRONMENT'] == 'dev'
          ? dotenv.env['DB_HOST_EMU']
          : dotenv.env['DB_HOST_IP'];
      if (serverIp == null) throw Exception("Server IP not configured");

      String url = "http://$serverIp/waste_less_chef/update_recipe_status.php";
      final response = await http.post(
        Uri.parse(url),
        body: {
          'user_id': userId.toString(),
          'recipe_id': recipeId.toString(),
          'status': 'Favourite',
        },
      );

      if (!mounted) return;

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['status'] == 'success') {
          if(mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Removed from favorites'), duration: Duration(seconds: 1)),
            );
          }
        } else {
          if (mounted && removedRecipeData != null && removedRecipeIndex != -1) {
            setState(() => _favoriteRecipes.insert(removedRecipeIndex, removedRecipeData!));
          }
          throw Exception(data['message'] ?? 'Failed to update status');
        }
      } else {
        throw Exception('Failed to update recipe status. Status: ${response.statusCode}');
      }
    } catch (e) {
      if (mounted && removedRecipeData != null && removedRecipeIndex != -1) {
        setState(() => _favoriteRecipes.insert(removedRecipeIndex, removedRecipeData!));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error unfavoriting recipe: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      drawer: Sidebar(),
      appBar: AppBar(
        backgroundColor: const Color(0xFF5A8F7B),
        title: const Text(
          'FAVORITE RECIPES',
          style: TextStyle(
              fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () {
            if (Navigator.canPop(context)) {
              Navigator.pop(context);
            } else {
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (context) => const HomeScreen()),
              );
            }
          },
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFF5A8F7B)))
          : _favoriteRecipes.isEmpty
          ? Center(
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Text(
            _message.isNotEmpty ? _message : 'You have no favorite recipes yet.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 18, color: Colors.grey[600]),
          ),
        ),
      )
          : RefreshIndicator(
        onRefresh: _fetchFavoriteRecipes,
        child: ListView.builder(
          padding: const EdgeInsets.all(8.0),
          itemCount: _favoriteRecipes.length,
          itemBuilder: (context, index) {
            final recipe = _favoriteRecipes[index];
            final recipeId = int.tryParse(recipe['RecipeID'].toString()) ?? 0;
            const bool isCurrentlyFavorite = true;

            return Card(
              margin: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 6.0),
              elevation: 2,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => FavouriteDetailsScreen(
                        recipe: recipe,
                        // CORRECTED: The onStatusUpdated parameter is removed
                      ),
                    ),
                  ).then((_) {
                    // This still works. It refreshes the list when the user
                    // navigates back from the details screen.
                    _fetchFavoriteRecipes();
                  });
                },
                child: Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (recipe['image_url'] != null && (recipe['image_url'] as String).isNotEmpty)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.network(
                            recipe['image_url'],
                            width: 80,
                            height: 80,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) =>
                                Container(
                                  width: 80,
                                  height: 80,
                                  decoration: BoxDecoration(
                                    color: Colors.grey[200],
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Icon(Icons.restaurant_menu, color: Colors.grey[400], size: 40),
                                ),
                          ),
                        )
                      else
                        Container(
                          width: 80,
                          height: 80,
                          decoration: BoxDecoration(
                            color: Colors.grey[200],
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(Icons.restaurant_menu, color: Colors.grey[400], size: 40),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              (recipe['Recipe_Name'] as String?)?.toTitleCase() ?? 'Unnamed Recipe',
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (recipe['CuisineType'] != null && (recipe['CuisineType'] as String).isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4.0),
                                child: Text(
                                  recipe['CuisineType'],
                                  style: TextStyle(fontSize: 13, color: Colors.grey[700]),
                                ),
                              ),
                            const SizedBox(height: 4),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.timer_outlined, size: 14, color: Colors.blueGrey),
                                const SizedBox(width: 4),
                                Text('${recipe['TotalTime'] ?? 'N/A'} min', style: TextStyle(fontSize: 13, color: Colors.blueGrey)),
                                const SizedBox(width: 10),
                                Icon(Icons.local_fire_department_outlined, size: 14, color: Colors.orange),
                                const SizedBox(width: 4),
                                Text('${recipe['Calories'] ?? 'N/A'} kcal', style: TextStyle(fontSize: 13, color: Colors.orange)),
                              ],
                            )
                          ],
                        ),
                      ),
                      IconButton(
                        icon: Icon(
                          isCurrentlyFavorite ? Icons.favorite : Icons.favorite_border,
                          color: isCurrentlyFavorite ? Colors.redAccent : Colors.grey,
                        ),
                        tooltip: 'Remove from Favorites',
                        onPressed: () {
                          if (recipeId > 0) {
                            _unfavoriteRecipe(recipeId);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
      bottomNavigationBar: BottomBar(),
    );
  }
}