// lib/expiry_alerts_page.dart
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:waste_less_chef/home.dart';
import 'package:waste_less_chef/recipe_details.dart'; // Assuming this path is correct
import 'package:waste_less_chef/session_manager.dart'; // For UserID if needed for recipe status
// import 'package:waste_less_chef/all_recipes.dart'; // Not strictly needed here for RecipeSearchPage logic but good for consistency if you copy UI elements
// import 'package:intl/intl.dart'; // For date formatting, if needed beyond custom logic


// --- Updated RecipeSearchPage ---
class RecipeSearchPage extends StatefulWidget {
  final String? initialSearchTerm;
  const RecipeSearchPage({super.key, this.initialSearchTerm});

  @override
  State<RecipeSearchPage> createState() => _RecipeSearchPageState();
}

class _RecipeSearchPageState extends State<RecipeSearchPage> {
  List<Map<String, dynamic>> _recipeResults = [];
  bool _isLoading = false;
  String? _errorMessage;
  String _baseAppUrl = ""; // For image URLs and API calls
  final TextEditingController _searchController = TextEditingController();

  final Map<int, bool> _favoriteStatus = {};
  String? _currentUserId;


  @override
  void initState() {
    super.initState();
    _currentUserId = SessionManager.getUserId();
    _loadEnv().then((_) {
      if (widget.initialSearchTerm != null && widget.initialSearchTerm!.isNotEmpty) {
        _searchController.text = widget.initialSearchTerm!;
        _searchRecipes(widget.initialSearchTerm!);
      }
    });
  }

  Future<void> _loadEnv() async {
    if (!dotenv.isInitialized) {
      try {
        await dotenv.load(fileName: ".env");
      } catch (e) {
        print("RecipeSearchPage: Error loading .env file: $e");
        if (mounted) {
          setState(() {
            _errorMessage = "Configuration error loading environment.";
          });
        }
        return;
      }
    }
    if (dotenv.isInitialized) {
      final env = dotenv.env['ENVIRONMENT'];
      final serverIp = env == 'dev' ? dotenv.env['DB_HOST_EMU'] : dotenv.env['DB_HOST_IP'];
      if (serverIp != null && serverIp.isNotEmpty) {
        String tempUrl = 'http://$serverIp/waste_less_chef';
        _baseAppUrl = tempUrl.endsWith('/') ? tempUrl.substring(0, tempUrl.length - 1) : tempUrl;
      } else {
        print("RecipeSearchPage: Server IP not found in .env.");
        if (mounted) {
          setState(() {
            _baseAppUrl = "";
            _errorMessage = "Server configuration not found.";
          });
        }
      }
    } else {
      if (mounted) {
        setState(() {
          _baseAppUrl = "";
          _errorMessage = "Environment not initialized.";
        });
      }
    }
  }

  Future<void> _searchRecipes(String foodNames) async {
    if (foodNames.trim().isEmpty) {
      if (mounted) {
        setState(() {
          _recipeResults = [];
          _isLoading = false;
          _errorMessage = "Please enter food items to search.";
        });
      }
      return;
    }
    if (_baseAppUrl.isEmpty) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = "App not configured. Cannot search recipes.";
        });
      }
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      String foodNamesParam = foodNames.split(',').map((name) => Uri.encodeComponent(name.trim())).join(',');
      String url = "$_baseAppUrl/search_recipes.php?food_names=$foodNamesParam";
      print("Searching recipes with URL: $url");

      final response = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
      if (!mounted) return;

      if (response.statusCode == 200) {
        if (response.body.trim().startsWith('<')) {
          print("HTML error received from server for search_recipes.php: ${response.body.substring(0, 100)}...");
          setState(() {
            _isLoading = false;
            _errorMessage = 'Received an invalid response from the server.';
            _recipeResults = [];
          });
          return;
        }
        final data = json.decode(response.body);
        if (data is List) {
          setState(() {
            _recipeResults = List<Map<String, dynamic>>.from(data);
            _isLoading = false;
            if (_recipeResults.isNotEmpty) _initializeFavoriteStatus();
          });
        } else if (data is Map && data['recipes'] is List) {
          setState(() {
            _recipeResults = List<Map<String, dynamic>>.from(data['recipes']);
            _isLoading = false;
            if (_recipeResults.isNotEmpty) _initializeFavoriteStatus();
          });
        } else {
          print("Unexpected data format from search_recipes.php: $data");
          setState(() {
            _isLoading = false;
            _errorMessage = 'Unexpected response format from server.';
            _recipeResults = [];
          });
        }
      } else {
        print("Failed to load recipes. Status: ${response.statusCode}, Body: ${response.body}");
        setState(() {
          _isLoading = false;
          _errorMessage = 'Failed to load recipes (Error ${response.statusCode}).';
          _recipeResults = [];
        });
      }
    } catch (e) {
      if (!mounted) return;
      print("Error searching recipes: $e");
      setState(() {
        _isLoading = false;
        _errorMessage = 'Error searching recipes. Check connection.';
        _recipeResults = [];
      });
    }
  }

  void _initializeFavoriteStatus() {
    if (_currentUserId == null) return;
    _favoriteStatus.clear(); // Clear previous statuses
    for (var recipe in _recipeResults) {
      final recipeId = recipe['RecipeID'] is String
          ? int.tryParse(recipe['RecipeID']) ?? 0
          : recipe['RecipeID'] as int? ?? 0; // Handle potential null
      if (recipeId > 0) {
        _favoriteStatus[recipeId] = false;
        _fetchRecipeStatus(recipeId);
      }
    }
  }

  Future<void> _fetchRecipeStatus(int recipeId) async {
    if (_currentUserId == null || _baseAppUrl.isEmpty || recipeId == 0) return;
    try {
      String url = "$_baseAppUrl/get_recipe_status.php?user_id=$_currentUserId&recipe_id=$recipeId";
      final response = await http.get(Uri.parse(url));
      if (!mounted) return;

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['status'] == 'success' && data['data'] != null && data['data']['recipe_status'] != null) {
          setState(() {
            _favoriteStatus[recipeId] = (data['data']['recipe_status'] == 'Favourite');
          });
        } else {
          if (mounted) setState(() => _favoriteStatus[recipeId] = false);
          print("get_recipe_status.php for RecipeID $recipeId: success false or data missing. Response: ${response.body}");
        }
      } else {
        if (mounted) setState(() => _favoriteStatus[recipeId] = false);
        print("get_recipe_status.php for RecipeID $recipeId: HTTP Error ${response.statusCode}. Body: ${response.body}");
      }
    } catch (e) {
      if (mounted) setState(() => _favoriteStatus[recipeId] = false);
      print('Error fetching recipe status for $recipeId: $e');
    }
  }

  Future<void> _toggleFavorite(int recipeId, String currentRecipeName) async {
    if (_currentUserId == null || _baseAppUrl.isEmpty || recipeId == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('User not logged in or recipe invalid.')),
      );
      return;
    }

    final bool oldStatus = _favoriteStatus[recipeId] ?? false;
    final bool newStatusBool = !oldStatus;
    final String newStatusString = newStatusBool ? 'Favourite' : 'Unused';

    // Optimistically update UI
    setState(() {
      _favoriteStatus[recipeId] = newStatusBool;
    });

    List<String> foodNamesForUpdate = [];
    if (_searchController.text.isNotEmpty) {
      foodNamesForUpdate = _searchController.text.split(',').map((e) => e.trim()).toList();
    } else if (widget.initialSearchTerm != null && widget.initialSearchTerm!.isNotEmpty) {
      foodNamesForUpdate = widget.initialSearchTerm!.split(',').map((e) => e.trim()).toList();
    }

    try {
      String url = "$_baseAppUrl/update_recipe_status.php";
      print("Toggling favorite for Recipe $recipeId to $newStatusString with food_names: ${json.encode(foodNamesForUpdate)}");

      final response = await http.post(
        Uri.parse(url),
        body: {
          'user_id': _currentUserId.toString(),
          'recipe_id': recipeId.toString(),
          'status': newStatusString,
          'food_names': json.encode(foodNamesForUpdate),
        },
      );
      if (!mounted) return;

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['status'] == 'success') {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('$currentRecipeName ${newStatusBool ? 'added to' : 'removed from'} favorites.'),
            ),
          );
        } else {
          setState(() {
            _favoriteStatus[recipeId] = oldStatus;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(data['message'] ?? 'Failed to update favorite status on server.')),
          );
          print("update_recipe_status.php failed: ${response.body}");
        }
      } else {
        setState(() { _favoriteStatus[recipeId] = oldStatus; });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Server error ${response.statusCode} updating favorite status.')),
        );
        print("update_recipe_status.php HTTP error ${response.statusCode}: ${response.body}");
      }
    } catch (e) {
      if (mounted) setState(() { _favoriteStatus[recipeId] = oldStatus; });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Network error updating favorite status.')),
      );
      print('Error toggling favorite for $recipeId: $e');
    }
  }


  String _getFullRecipeImageUrl(String? relativePath) {
    if (relativePath == null || relativePath.isEmpty) {
      return "";
    }
    if (relativePath.startsWith('http://') || relativePath.startsWith('https://')) {
      return relativePath;
    }
    if (_baseAppUrl.isNotEmpty) {
      String pathSegment = relativePath.startsWith('/') ? relativePath.substring(1) : relativePath;
      return "$_baseAppUrl/$pathSegment";
    }
    return "";
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Color themeColor = const Color(0xFF5A8F7B);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.initialSearchTerm != null ? 'Recipes for ${widget.initialSearchTerm}' : 'Find Recipes', style: const TextStyle(color: Colors.white)),
        backgroundColor: themeColor,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Enter food items (e.g., chicken, tomato)',
                prefixIcon: Icon(Icons.search, color: themeColor),
                suffixIcon: IconButton(
                  icon: Icon(Icons.send, color: themeColor),
                  onPressed: () {
                    _searchRecipes(_searchController.text);
                    FocusScope.of(context).unfocus();
                  },
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(25.0),
                  borderSide: BorderSide(color: themeColor),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(25.0),
                  borderSide: BorderSide(color: themeColor, width: 2.0),
                ),
              ),
              onSubmitted: (value) {
                _searchRecipes(value);
              },
            ),
          ),
          if (_isLoading)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (_errorMessage != null)
            Expanded(child: Center(child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Text(_errorMessage!, style: const TextStyle(color: Colors.red, fontSize: 16), textAlign: TextAlign.center),
            )))
          else if (_recipeResults.isEmpty && _searchController.text.isNotEmpty)
              Expanded(child: Center(child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Text("No recipes found for '${_searchController.text}'. Try different ingredients.", textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
              )))
            else if (_recipeResults.isEmpty && (widget.initialSearchTerm == null || widget.initialSearchTerm!.isEmpty) && _searchController.text.isEmpty)
                Expanded(child: Center(child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Text("Enter ingredients above to find recipes!", textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: Colors.grey.shade700)),
                )))
              else
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
                    itemCount: _recipeResults.length,
                    itemBuilder: (context, index) {
                      final recipe = _recipeResults[index];
                      final recipeId = recipe['RecipeID'] is String
                          ? int.tryParse(recipe['RecipeID']) ?? 0
                          : recipe['RecipeID'] as int? ?? 0;
                      final isFavorite = recipeId > 0 ? (_favoriteStatus[recipeId] ?? false) : false;
                      final recipeName = recipe['Recipe_Name'] ?? 'Unnamed Recipe';

                      List<String> ingredientsList = [];
                      if (recipe['Ingredients'] is String) {
                        ingredientsList = (recipe['Ingredients'] as String)
                            .split(',')
                            .map((e) => e.trim())
                            .where((e) => e.isNotEmpty)
                            .take(3)
                            .toList();
                      }

                      String imageUrl = _getFullRecipeImageUrl(recipe['image_url']);

                      return Card(
                        elevation: 3,
                        margin: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 4.0),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15.0)),
                        child: InkWell(
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => RecipeDetailsScreen(
                                    recipe: {
                                      ...recipe,
                                      'RecipeID': recipeId,
                                      'selected_food_names': _searchController.text.split(','),
                                    },
                                    onStatusUpdated: () {
                                      _fetchRecipeStatus(recipeId);
                                    }
                                ),
                              ),
                            );
                          },
                          borderRadius: BorderRadius.circular(15.0),
                          child: Padding(
                            padding: const EdgeInsets.all(12.0),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(10.0),
                                  child: imageUrl.isNotEmpty
                                      ? Image.network(
                                    imageUrl,
                                    width: 90,
                                    height: 90,
                                    fit: BoxFit.cover,
                                    errorBuilder: (context, error, stackTrace) =>
                                        Container(
                                          width: 90,
                                          height: 90,
                                          decoration: BoxDecoration(
                                              color: Colors.grey.shade200,
                                              borderRadius: BorderRadius.circular(10.0)
                                          ),
                                          child: Icon(Icons.restaurant_menu, color: Colors.grey.shade400, size: 40),
                                        ),
                                    loadingBuilder: (BuildContext context, Widget child, ImageChunkEvent? loadingProgress) {
                                      if (loadingProgress == null) return child;
                                      return Container(
                                        width: 90,
                                        height: 90,
                                        decoration: BoxDecoration(
                                            color: Colors.grey.shade200,
                                            borderRadius: BorderRadius.circular(10.0)
                                        ),
                                        child: Center(
                                          child: CircularProgressIndicator(
                                            value: loadingProgress.expectedTotalBytes != null
                                                ? loadingProgress.cumulativeBytesLoaded / loadingProgress.expectedTotalBytes!
                                                : null,
                                            strokeWidth: 2.0,
                                            valueColor: AlwaysStoppedAnimation<Color>(themeColor),
                                          ),
                                        ),
                                      );
                                    },
                                  )
                                      : Container(
                                    width: 90,
                                    height: 90,
                                    decoration: BoxDecoration(
                                        color: Colors.grey.shade200,
                                        borderRadius: BorderRadius.circular(10.0)
                                    ),
                                    child: Icon(Icons.restaurant_menu, color: Colors.grey.shade400, size: 40),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        recipeName,
                                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Color(0xFF333333)),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      if (recipe['CuisineType'] != null && recipe['CuisineType'].isNotEmpty)
                                        Padding(
                                          padding: const EdgeInsets.only(top: 4.0),
                                          child: Text(
                                            recipe['CuisineType'],
                                            style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
                                          ),
                                        ),
                                      if (ingredientsList.isNotEmpty)
                                        Padding(
                                          padding: const EdgeInsets.only(top: 5.0),
                                          child: Text(
                                            "Uses: ${ingredientsList.join(', ')}${(recipe['Ingredients']?.toString().split(',').length ?? 0) > 3 ? '...' : ''}",
                                            style: TextStyle(fontSize: 12, color: Colors.grey.shade600, fontStyle: FontStyle.italic),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      if (recipe['match_score'] != null)
                                        Padding(
                                          padding: const EdgeInsets.only(top: 4.0),
                                          child: Text(
                                            "Match: ${(double.tryParse(recipe['match_score'].toString()) ?? 0.0 * 100).toStringAsFixed(0)}%",
                                            style: TextStyle(fontSize: 12, color: themeColor, fontWeight: FontWeight.w600),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                if (_currentUserId != null)
                                  IconButton(
                                    icon: Icon(
                                      isFavorite ? Icons.favorite : Icons.favorite_border,
                                      color: isFavorite ? Colors.red.shade600 : Colors.grey.shade400,
                                      size: 26,
                                    ),
                                    onPressed: () {
                                      if (recipeId > 0) {
                                        _toggleFavorite(recipeId, recipeName);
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
        ],
      ),
    );
  }
}


// --- ExpiryAlertItem Model and ExpiryStatus Enum/Extension (Keep as is from previous version) ---
class ExpiryAlertItem {
  final int foodId;
  final String foodName;
  final String? foodImage; // Relative path
  final int expiryId;
  final DateTime expiryDate;
  final int quantity;
  final String placeStore;
  final String batchNumber;
  final int daysUntilExpiry;
  final ExpiryStatus status;

  ExpiryAlertItem({
    required this.foodId,
    required this.foodName,
    this.foodImage,
    required this.expiryId,
    required this.expiryDate,
    required this.quantity,
    required this.placeStore,
    required this.batchNumber,
  })  : daysUntilExpiry = expiryDate.difference(DateTime.now().copyWith(hour: 0, minute: 0, second: 0, millisecond: 0, microsecond: 0)).inDays,
        status = _calculateStatus(expiryDate);

  static ExpiryStatus _calculateStatus(DateTime expiryDate) {
    final today = DateTime.now().copyWith(hour: 0, minute: 0, second: 0, millisecond: 0, microsecond: 0);
    final differenceInDays = expiryDate.difference(today).inDays;

    if (differenceInDays < 0) {
      return ExpiryStatus.expired;
    } else if (differenceInDays == 0) {
      return ExpiryStatus.expiringToday;
    } else if (differenceInDays <= 3) {
      return ExpiryStatus.expiringIn3Days;
    } else if (differenceInDays <= 7) {
      return ExpiryStatus.expiringIn7Days;
    } else {
      return ExpiryStatus.expiringSoon;
    }
  }

  factory ExpiryAlertItem.fromJson(Map<String, dynamic> json) {
    return ExpiryAlertItem(
      foodId: int.tryParse(json['FoodID'].toString()) ?? 0,
      foodName: json['FoodName'] ?? 'Unknown Food',
      foodImage: json['FoodImage'],
      expiryId: int.tryParse(json['ExpiryID'].toString()) ?? 0,
      expiryDate: DateTime.tryParse(json['Expiry_Date'] ?? '') ?? DateTime.now(),
      quantity: int.tryParse(json['Quantity'].toString()) ?? 0,
      placeStore: json['Place_Store'] ?? 'Unknown',
      batchNumber: json['Batch_Number'] ?? '',
    );
  }
}

enum ExpiryStatus {
  expired,
  expiringToday,
  expiringIn3Days,
  expiringIn7Days,
  expiringSoon,
  unknown
}

extension ExpiryStatusExtension on ExpiryStatus {
  String get displayName {
    switch (this) {
      case ExpiryStatus.expired:
        return 'Expired Items';
      case ExpiryStatus.expiringToday:
        return 'Expiring Today';
      case ExpiryStatus.expiringIn3Days:
        return 'Expiring Within 3 Days';
      case ExpiryStatus.expiringIn7Days:
        return 'Expiring Within 7 Days';
      case ExpiryStatus.expiringSoon:
        return 'Expiring Later';
      default:
        return 'Other Items';
    }
  }

  Color get color {
    switch (this) {
      case ExpiryStatus.expired:
        return Colors.red.shade800;
      case ExpiryStatus.expiringToday:
        return Colors.red.shade600;
      case ExpiryStatus.expiringIn3Days:
        return Colors.orange.shade700;
      case ExpiryStatus.expiringIn7Days:
        return Colors.amber.shade800;
      case ExpiryStatus.expiringSoon:
        return const Color(0xFF4CAF50); // Main theme green
      default:
        return Colors.grey.shade600;
    }
  }

  IconData get icon {
    switch (this) {
      case ExpiryStatus.expired:
        return Icons.do_not_disturb_on_total_silence_rounded;
      case ExpiryStatus.expiringToday:
        return Icons.notification_important_rounded;
      case ExpiryStatus.expiringIn3Days:
        return Icons.av_timer_rounded;
      case ExpiryStatus.expiringIn7Days:
        return Icons.hourglass_empty_rounded;
      case ExpiryStatus.expiringSoon:
        return Icons.check_circle_outline_rounded;
      default:
        return Icons.inventory_2_outlined;
    }
  }
}
// --- End of Model and Enum ---

// --- Sort Enums ---
enum SortCriteria {
  byExpiryDate,
  byFoodName,
  byQuantity,
}

extension SortCriteriaExtension on SortCriteria {
  String get displayName {
    switch (this) {
      case SortCriteria.byExpiryDate:
        return 'Expiry Date';
      case SortCriteria.byFoodName:
        return 'Food Name';
      case SortCriteria.byQuantity:
        return 'Quantity';
    }
  }
}

enum SortDirection {
  ascending,
  descending,
}

extension SortDirectionExtension on SortDirection {
  String get displayName {
    switch (this) {
      case SortDirection.ascending:
        return 'Ascending';
      case SortDirection.descending:
        return 'Descending';
    }
  }
}
// --- End of Sort Enums ---


class ExpiryAlertsPage extends StatefulWidget {
  const ExpiryAlertsPage({super.key});

  @override
  State<ExpiryAlertsPage> createState() => _ExpiryAlertsPageState();
}

class _ExpiryAlertsPageState extends State<ExpiryAlertsPage>
    with SingleTickerProviderStateMixin {
  List<ExpiryAlertItem> _alerts = [];
  bool _isLoading = true;
  String? _errorMessage;
  String _baseAppUrl = "";
  int? _currentUserId;

  late AnimationController _animationController;
  late Animation<double> _listFadeAnimation;

  final List<ExpiryStatus> _statusOrder = [
    ExpiryStatus.expired,
    ExpiryStatus.expiringToday,
    ExpiryStatus.expiringIn3Days,
    ExpiryStatus.expiringIn7Days,
    ExpiryStatus.expiringSoon,
  ];

  final Color _themeColor = const Color(0xFF5A8F7B);
  final Color _scaffoldBgColor = const Color(0xFFF0F4F3);

  SortCriteria _currentSortCriteria = SortCriteria.byExpiryDate;
  SortDirection _currentSortDirection = SortDirection.ascending;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _listFadeAnimation = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeOutCubic,
    );
    _loadConfigAndFetchAlerts();
  }

  Future<void> _loadConfigAndFetchAlerts() async {
    await _loadEnv();
    if (!mounted) return;
    if (_currentUserId == null || _baseAppUrl.isEmpty) {
      setState(() {
        _isLoading = false;
        _errorMessage = _currentUserId == null
            ? "User not identified. Please log in again."
            : "App configuration error. Cannot fetch alerts.";
      });
      return;
    }
    await _fetchExpiryAlerts();
  }

  Future<void> _loadEnv() async {
    String? userIdStr = SessionManager.getUserId();
    if (userIdStr != null && userIdStr.isNotEmpty) {
      _currentUserId = int.tryParse(userIdStr);
    }

    if (!dotenv.isInitialized) {
      try {
        await dotenv.load(fileName: ".env");
      } catch (e) {
        print("ExpiryAlertsPage: Error loading .env file: $e");
      }
    }
    if (dotenv.isInitialized) {
      final env = dotenv.env['ENVIRONMENT'];
      final serverIp = env == 'dev' ? dotenv.env['DB_HOST_EMU'] : dotenv.env['DB_HOST_IP'];
      if (serverIp != null && serverIp.isNotEmpty) {
        String tempUrl = 'http://$serverIp/waste_less_chef';
        _baseAppUrl = tempUrl.endsWith('/') ? tempUrl.substring(0, tempUrl.length - 1) : tempUrl;
      } else {
        print("ExpiryAlertsPage: Server IP not found in .env.");
        if(mounted) {
          setState(() {
            _baseAppUrl = "";
          });
        }
      }
    } else {
      if(mounted) {
        setState(() {
          _baseAppUrl = "";
        });
      }
    }
  }

  void _sortAlerts() {
    if (_alerts.isEmpty) return;
    _alerts.sort((a, b) {
      int comparison;
      switch (_currentSortCriteria) {
        case SortCriteria.byExpiryDate:
          comparison = a.expiryDate.compareTo(b.expiryDate);
          break;
        case SortCriteria.byFoodName:
          comparison = a.foodName.toLowerCase().compareTo(b.foodName.toLowerCase());
          break;
        case SortCriteria.byQuantity:
          comparison = a.quantity.compareTo(b.quantity);
          break;
      }
      return _currentSortDirection == SortDirection.ascending ? comparison : -comparison;
    });
  }

  Future<void> _fetchExpiryAlerts({bool showLoading = true}) async {
    if (_currentUserId == null || _baseAppUrl.isEmpty) return;
    if (!mounted) return;

    if (showLoading) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final response = await http.post(
        Uri.parse('$_baseAppUrl/get_expiry_alerts.php'),
        body: {'user_id': _currentUserId.toString()},
      ).timeout(const Duration(seconds: 20));

      if (!mounted) return;

      if (response.statusCode == 200) {
        if (response.body.trim().startsWith('<')) {
          print("HTML error received from server for get_expiry_alerts: ${response.body.substring(0, 100)}...");
          setState(() {
            _isLoading = false;
            _errorMessage = 'Received an invalid response from the server.';
          });
          return;
        }
        final data = json.decode(response.body);
        if (data['success'] == true && data['alerts'] != null) {
          List<dynamic> alertsJson = data['alerts'];
          setState(() {
            _alerts = alertsJson
                .map((jsonItem) {
              try { return ExpiryAlertItem.fromJson(jsonItem); }
              catch (e) { print("Error parsing item: $jsonItem, Error: $e"); return null; }
            })
                .where((item) => item != null).cast<ExpiryAlertItem>().toList();
            _sortAlerts();
            _isLoading = false;
            if(_alerts.isNotEmpty && showLoading) _animationController.forward(from: 0.0);
          });
        } else {
          setState(() {
            _isLoading = false;
            _errorMessage = data['message'] ?? 'Failed to load alerts.';
            _alerts = [];
          });
        }
      } else {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Server error (${response.statusCode}).';
          _alerts = [];
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Connection error. Please check your network.';
        _alerts = [];
      });
      print("Error fetching expiry alerts: $e");
    }
  }

  Map<ExpiryStatus, List<ExpiryAlertItem>> _groupAlertsByStatus() {
    final Map<ExpiryStatus, List<ExpiryAlertItem>> grouped = {};
    for (var alert in _alerts) { // _alerts is already globally sorted
      (grouped[alert.status] ??= []).add(alert);
    }
    return grouped;
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  String _getFullImageUrl(String? relativePath) {
    if (relativePath == null || relativePath.isEmpty || _baseAppUrl.isEmpty) {
      return "";
    }
    String pathSegment = relativePath.startsWith('/') ? relativePath.substring(1) : relativePath;
    return "$_baseAppUrl/$pathSegment";
  }

  Future<bool> _updateItemQuantityApi(int expiryId, int newQuantity) async {
    if (_baseAppUrl.isEmpty || _currentUserId == null) {
      print("Base App URL or UserID is not set. Cannot update item quantity.");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Configuration error. Please try again later.')),
        );
      }
      return false;
    }

    final String apiUrl = '$_baseAppUrl/update_expiry_item_quantity.php';
    try {
      final response = await http.post(
        Uri.parse(apiUrl),
        body: {
          'expiry_id': expiryId.toString(),
          'quantity': newQuantity.toString(),
        },
      ).timeout(const Duration(seconds: 15));

      if (!mounted) return false;

      if (response.statusCode == 200) {
        if (response.body.trim().startsWith('<')) {
          print("API Call: HTML error received from server for update_expiry_item_quantity.php: ${response.body.substring(0,100)}...");
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Server returned an invalid response while updating inventory.')),
          );
          return false;
        }
        final data = json.decode(response.body);
        if (data['success'] == true) {
          print("API Call: Successfully updated ExpiryID $expiryId to quantity $newQuantity.");
          return true;
        } else {
          print("API Call: Failed to update ExpiryID $expiryId. Server message: ${data['message']}");
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(data['message'] ?? 'Failed to update item inventory.')),
          );
          return false;
        }
      } else {
        print("API Call: Error updating ExpiryID $expiryId. Status code: ${response.statusCode}, Body: ${response.body}");
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Server error (${response.statusCode}) while updating item inventory.')),
        );
        return false;
      }
    } catch (e) {
      if (!mounted) return false;
      print("API Call: Exception while updating ExpiryID $expiryId: $e");
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Network error. Could not update item inventory.')),
      );
      return false;
    }
  }

  Future<bool> _markFoodItemAsUsedInRecipesApi(int foodId) async {
    if (_baseAppUrl.isEmpty || _currentUserId == null) {
      print("Base App URL or UserID is not set. Cannot update recipe ingredient status.");
      return false;
    }
    final String apiUrl = '$_baseAppUrl/update_food_usage_in_recipes.php';
    try {
      final response = await http.post(
        Uri.parse(apiUrl),
        body: {
          'user_id': _currentUserId.toString(),
          'food_id': foodId.toString(),
          'status': 'Used',
        },
      ).timeout(const Duration(seconds: 15));

      if (!mounted) return false;

      if (response.statusCode == 200) {
        if (response.body.trim().startsWith('<')) {
          print("API Call: HTML error received from server for update_food_usage_in_recipes.php: ${response.body.substring(0,100)}...");
          return false;
        }
        final data = json.decode(response.body);
        if (data['success'] == true) {
          print("API Call: Successfully marked FoodID $foodId as 'Used' in recipes for UserID $_currentUserId.");
          return true;
        } else {
          print("API Call: Failed to mark FoodID $foodId as 'Used' in recipes. Server message: ${data['message']}");
          return false;
        }
      } else {
        print("API Call: Error marking FoodID $foodId as 'Used'. Status code: ${response.statusCode}, Body: ${response.body}");
        return false;
      }
    } catch (e) {
      if (!mounted) return false;
      print("API Call: Exception while marking FoodID $foodId as 'Used' in recipes: $e");
      return false;
    }
  }

  Future<bool> _removeItemFromTrackingApi(int expiryId) async {
    print("API Call: Attempting to remove ExpiryID $expiryId from tracking.");

    if (_baseAppUrl.isEmpty || _currentUserId == null) {
      print("Base App URL or UserID is not set. Cannot remove item.");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Configuration error. Please try again later.')),
        );
      }
      return false;
    }

    final String apiUrl = '$_baseAppUrl/remove_expiry_item.php';
    try {
      final response = await http.post(
        Uri.parse(apiUrl),
        body: {
          'user_id': _currentUserId.toString(),
          'expiry_id': expiryId.toString(),
        },
      ).timeout(const Duration(seconds: 15));

      if (!mounted) return false;

      if (response.statusCode == 200) {
        if (response.body.trim().startsWith('<')) {
          print("API Call: HTML error received from server for remove_expiry_item.php: ${response.body.substring(0,100)}...");
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Server returned an invalid response while removing item.')),
          );
          return false;
        }
        final data = json.decode(response.body);
        if (data['success'] == true) {
          print("API Call: Successfully removed ExpiryID $expiryId.");
          return true;
        } else {
          print("API Call: Failed to remove ExpiryID $expiryId. Server message: ${data['message']}");
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(data['message'] ?? 'Failed to remove item.')),
          );
          return false;
        }
      } else {
        print("API Call: Error removing ExpiryID $expiryId. Status code: ${response.statusCode}, Body: ${response.body}");
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Server error (${response.statusCode}) while removing item.')),
        );
        return false;
      }
    } catch (e) {
      if (!mounted) return false;
      print("API Call: Exception while removing ExpiryID $expiryId: $e");
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Network error. Could not remove item.')),
      );
      return false;
    }
  }


  void _showSortOptions() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.0)),
      ),
      builder: (BuildContext bc) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setModalState) {
            return SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Wrap(
                  children: <Widget>[
                    Center(
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 12.0),
                        width: 40, height: 4,
                        decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8.0),
                      child: Text("Sort By", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: _themeColor)),
                    ),
                    RadioListTile<SortCriteria>(
                      title: Text(SortCriteria.byExpiryDate.displayName),
                      value: SortCriteria.byExpiryDate,
                      groupValue: _currentSortCriteria,
                      onChanged: (SortCriteria? value) {
                        if (value != null) {
                          setModalState(() {
                            _currentSortCriteria = value;
                          });
                        }
                      },
                      activeColor: _themeColor,
                      controlAffinity: ListTileControlAffinity.trailing,
                    ),
                    RadioListTile<SortCriteria>(
                      title: Text(SortCriteria.byFoodName.displayName),
                      value: SortCriteria.byFoodName,
                      groupValue: _currentSortCriteria,
                      onChanged: (SortCriteria? value) {
                        if (value != null) {
                          setModalState(() {
                            _currentSortCriteria = value;
                          });
                        }
                      },
                      activeColor: _themeColor,
                      controlAffinity: ListTileControlAffinity.trailing,
                    ),
                    RadioListTile<SortCriteria>(
                      title: Text(SortCriteria.byQuantity.displayName),
                      value: SortCriteria.byQuantity,
                      groupValue: _currentSortCriteria,
                      onChanged: (SortCriteria? value) {
                        if (value != null) {
                          setModalState(() {
                            _currentSortCriteria = value;
                          });
                        }
                      },
                      activeColor: _themeColor,
                      controlAffinity: ListTileControlAffinity.trailing,
                    ),
                    const Divider(height: 20, thickness: 1),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8.0),
                      child: Text("Order", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: _themeColor)),
                    ),
                    RadioListTile<SortDirection>(
                      title: Text(SortDirection.ascending.displayName),
                      value: SortDirection.ascending,
                      groupValue: _currentSortDirection,
                      onChanged: (SortDirection? value) {
                        if (value != null) {
                          setModalState(() {
                            _currentSortDirection = value;
                          });
                        }
                      },
                      activeColor: _themeColor,
                      controlAffinity: ListTileControlAffinity.trailing,
                    ),
                    RadioListTile<SortDirection>(
                      title: Text(SortDirection.descending.displayName),
                      value: SortDirection.descending,
                      groupValue: _currentSortDirection,
                      onChanged: (SortDirection? value) {
                        if (value != null) {
                          setModalState(() {
                            _currentSortDirection = value;
                          });
                        }
                      },
                      activeColor: _themeColor,
                      controlAffinity: ListTileControlAffinity.trailing,
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 16.0),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            child: Text('Cancel', style: TextStyle(color: _themeColor)),
                            onPressed: () => Navigator.pop(context),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                                backgroundColor: _themeColor,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))
                            ),
                            child: const Text('Apply Sort'),
                            onPressed: () {
                              Navigator.pop(context);
                              setState(() {
                                _sortAlerts();
                              });
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Alerts sorted by ${_currentSortCriteria.displayName} (${_currentSortDirection.displayName}).'),
                                  duration: const Duration(seconds: 2),
                                ),
                              );
                            },
                          ),
                        ],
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
  }


  @override
  Widget build(BuildContext context) {
    Widget bodyContent;

    if (_isLoading) {
      bodyContent = Center(child: CircularProgressIndicator(valueColor: AlwaysStoppedAnimation<Color>(_themeColor)));
    } else if (_errorMessage != null) {
      bodyContent = _buildErrorState();
    } else if (_alerts.isEmpty) {
      bodyContent = _buildEmptyState();
    } else {
      // Decide rendering strategy based on sort criteria
      if (_currentSortCriteria == SortCriteria.byExpiryDate) {
        // --- Grouped View for Expiry Date Sorting ---
        final groupedAlerts = _groupAlertsByStatus();
        List<ExpiryStatus> currentDisplayStatusOrder = List.from(_statusOrder);
        if (_currentSortDirection == SortDirection.descending) {
          currentDisplayStatusOrder = _statusOrder.reversed.toList();
        }

        bodyContent = FadeTransition(
          opacity: _listFadeAnimation,
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 12.0),
            itemCount: currentDisplayStatusOrder.length,
            itemBuilder: (context, index) {
              final status = currentDisplayStatusOrder[index];
              final itemsForStatus = groupedAlerts[status] ?? [];
              if (itemsForStatus.isEmpty) {
                return const SizedBox.shrink();
              }
              return _buildStatusSection(status, itemsForStatus);
            },
          ),
        );
      } else {
        // --- Flat List View for Name/Quantity Sorting ---
        // _alerts list is already globally sorted by _sortAlerts()
        bodyContent = FadeTransition(
          opacity: _listFadeAnimation,
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 12.0),
            itemCount: _alerts.length,
            itemBuilder: (context, index) {
              final item = _alerts[index];
              // Each item is rendered as a card.
              // _buildAlertCard expects an ExpiryAlertItem.
              return _buildAlertCard(item);
            },
          ),
        );
      }
    }

    return Scaffold(
      backgroundColor: _scaffoldBgColor,
      appBar: AppBar(
        title: const Text('Expiry Alerts', style: TextStyle(fontWeight: FontWeight.w600, color: Colors.white)),
        backgroundColor: _themeColor,
        elevation: 1.0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(builder: (context) => const HomeScreen()),
            );
          },
        ),
        flexibleSpace: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [_themeColor, Color.lerp(_themeColor, Colors.black, 0.15)!],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.sort_rounded, color: Colors.white),
            tooltip: 'Sort Alerts',
            onPressed: _showSortOptions,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _fetchExpiryAlerts(showLoading: false),
        color: _themeColor,
        backgroundColor: Colors.white,
        child: bodyContent,
      ),
    );
  }


  Widget _buildErrorState() {
    return LayoutBuilder(builder: (context, constraints) {
      return SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Icon(Icons.wifi_off_rounded, color: Colors.orange.shade400, size: 70),
                  const SizedBox(height: 20),
                  Text(
                    'Connection Trouble',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.grey.shade800),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _errorMessage!,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, color: Colors.grey.shade600),
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton.icon(
                    icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                    label: const Text('TRY AGAIN', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    onPressed: () => _loadConfigAndFetchAlerts(),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: _themeColor,
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30))),
                  )
                ],
              ),
            ),
          ),
        ),
      );
    });
  }

  Widget _buildEmptyState() {
    return LayoutBuilder(builder: (context, constraints) {
      return SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Image.asset('images/empty_alerts.png', height: 160, color: _themeColor.withOpacity(0.7)),
                  const SizedBox(height: 24),
                  Text(
                    'Nothing to Show Yet!',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: _themeColor),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Add items to your inventory to start tracking their expiry dates here.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, color: Colors.grey.shade600, height: 1.4),
                  ),
                  const SizedBox(height: 20),
                  ElevatedButton.icon(
                    icon: const Icon(Icons.add_circle_outline_rounded, color: Colors.white),
                    label: const Text('ADD ITEM', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    onPressed: () {
                      // TODO: Navigate to Add Item Page
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Navigate to Add Item Page (Not Implemented)')),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                        backgroundColor: _themeColor,
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30))),
                  )
                ],
              ),
            ),
          ),
        ),
      );
    });
  }

  Widget _buildStatusSection(ExpiryStatus status, List<ExpiryAlertItem> items) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18.0),
      child: Theme(
        data: Theme.of(context).copyWith(
          dividerColor: Colors.transparent,
          visualDensity: VisualDensity.compact,
        ),
        child: ExpansionTile(
          key: PageStorageKey<String>('${status.displayName}_${_currentSortCriteria.name}_${_currentSortDirection.name}'), // More specific key for state preservation
          backgroundColor: Colors.white.withOpacity(0.8),
          collapsedBackgroundColor: Colors.white,
          tilePadding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 4.0),
          iconColor: status.color,
          collapsedIconColor: Colors.grey.shade700,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(15.0),
              side: BorderSide(color: Colors.grey.shade200, width: 1.0)
          ),
          collapsedShape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(15.0),
              side: BorderSide(color: Colors.grey.shade200, width: 1.0)
          ),
          maintainState: true,
          initiallyExpanded: status == ExpiryStatus.expired ||
              status == ExpiryStatus.expiringToday ||
              status == ExpiryStatus.expiringIn3Days,
          leading: Container(
            padding: const EdgeInsets.all(10.0),
            decoration: BoxDecoration(
              color: status.color.withOpacity(0.12),
              borderRadius: BorderRadius.circular(10.0),
            ),
            child: Icon(status.icon, color: status.color, size: 24),
          ),
          title: Text(
            '${status.displayName} (${items.length})',
            style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 16.5,
                color: Colors.black87),
          ),
          childrenPadding: const EdgeInsets.only(left:12.0, right: 12.0, bottom: 10.0, top: 0),
          children: items.map((item) => _buildAlertCard(item)).toList(),
        ),
      ),
    );
  }

  Widget _buildAlertCard(ExpiryAlertItem item) {
    String fullImageUrl = _getFullImageUrl(item.foodImage);
    int days = item.daysUntilExpiry;
    String daysText;
    Color daysTextColor = item.status.color;

    if (days < 0) {
      daysText = "EXPIRED ${-days} DAY${-days == 1 ? '' : 'S'} AGO";
    } else if (days == 0) {
      daysText = "EXPIRES TODAY";
    } else {
      daysText = "EXPIRES IN $days DAY${days == 1 ? '' : 'S'}";
    }

    return Container(
      key: ValueKey(item.expiryId),
      margin: const EdgeInsets.symmetric(vertical: 6.0),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12.0),
        border: Border.all(color: Colors.grey.shade200.withOpacity(0.8), width: 1.0),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withOpacity(0.06),
            spreadRadius: 0,
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () { _showItemActions(context, item); },
          borderRadius: BorderRadius.circular(12.0),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 10.0),
            child: Row(
              children: [
                Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8.0),
                    color: Colors.grey.shade100,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8.0),
                    child: fullImageUrl.isNotEmpty
                        ? Image.network(
                      fullImageUrl,
                      fit: BoxFit.cover,
                      loadingBuilder: (context, child, loadingProgress) {
                        if (loadingProgress == null) return child;
                        return Center(
                          child: SizedBox(
                            width: 18, height: 18,
                            child: CircularProgressIndicator(
                              value: loadingProgress.expectedTotalBytes != null
                                  ? loadingProgress.cumulativeBytesLoaded / loadingProgress.expectedTotalBytes! : null,
                              strokeWidth: 1.5,
                              valueColor: AlwaysStoppedAnimation<Color>(_themeColor),
                            ),
                          ),
                        );
                      },
                      errorBuilder: (context, error, stackTrace) {
                        return Icon(Icons.image_not_supported_outlined, color: Colors.grey.shade400, size: 28);
                      },
                    )
                        : Icon(Icons.inventory_2_outlined, color: _themeColor.withOpacity(0.6), size: 28),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.foodName,
                        style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: Color(0xFF222222)),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        daysText,
                        style: TextStyle(fontSize: 12.5, color: daysTextColor, fontWeight: FontWeight.bold, letterSpacing: 0.5),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(Icons.storefront_outlined, size: 14, color: Colors.grey.shade500),
                          const SizedBox(width: 4),
                          Text(
                            item.placeStore,
                            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                          ),
                          const Text(" • ", style: TextStyle(color: Colors.grey)),
                          Icon(Icons.production_quantity_limits_rounded, size: 14, color: Colors.grey.shade500),
                          const SizedBox(width: 4),
                          Text(
                            'Qty: ${item.quantity}',
                            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Icon(Icons.more_vert_rounded, size: 22, color: Colors.grey.shade400),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showItemActions(BuildContext sheetContext, ExpiryAlertItem item) {
    showModalBottomSheet(
      context: sheetContext,
      backgroundColor: Colors.white,
      elevation: 5,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(25.0)),
      ),
      builder: (BuildContext bc) {
        return Padding(
          padding: const EdgeInsets.only(top: 8.0, bottom: 16.0, left:8.0, right:8.0),
          child: Wrap(
            children: <Widget>[
              Center(
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 8.0),
                  width: 40, height: 4,
                  decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(10)),
                ),
              ),
              _buildActionListTile(
                icon: Icons.check_circle_outline_rounded,
                text: 'Mark as Used (All Quantity)',
                color: _themeColor,
                onTap: () async {
                  Navigator.pop(bc);

                  bool confirmMarkAsUsed = await showDialog(
                    context: sheetContext,
                    builder: (dialogContext) => AlertDialog(
                      title: const Text('Confirm Action'),
                      content: Text('Are you sure you want to mark all quantity of "${item.foodName}" as used? This will set its inventory quantity to 0 and update its usage status in recipes.'),
                      actions: <Widget>[
                        TextButton(
                          child: const Text('Cancel'),
                          onPressed: () => Navigator.of(dialogContext).pop(false),
                        ),
                        TextButton(
                          child: Text('Mark as Used', style: TextStyle(color: _themeColor)),
                          onPressed: () => Navigator.of(dialogContext).pop(true),
                        ),
                      ],
                    ),
                  ) ?? false;

                  if (confirmMarkAsUsed) {
                    bool quantityUpdated = await _updateItemQuantityApi(item.expiryId, 0);
                    if (!mounted) return;

                    if (quantityUpdated) {
                      ScaffoldMessenger.of(sheetContext).showSnackBar(
                          SnackBar(content: Text('${item.foodName} marked as used from inventory.'))
                      );

                      bool recipeStatusUpdated = await _markFoodItemAsUsedInRecipesApi(item.foodId);
                      if (!mounted) return;

                      if (recipeStatusUpdated) {
                        ScaffoldMessenger.of(sheetContext).showSnackBar(
                            SnackBar(content: Text('${item.foodName} usage status updated in recipes.'))
                        );
                      } else {
                        print('Could not update ${item.foodName} status in recipes, but inventory was updated.');
                      }
                      _fetchExpiryAlerts(showLoading: false);
                    }
                  }
                },
              ),
              const Divider(height: 16, indent: 16, endIndent: 16),
              _buildActionListTile(
                icon: Icons.delete_forever_rounded,
                text: 'Remove from Tracking',
                color: Colors.red.shade700,
                isDestructive: true,
                onTap: () async {
                  Navigator.pop(bc);
                  final bool? confirmed = await showDialog<bool>(
                    context: sheetContext,
                    builder: (BuildContext dialogContext) {
                      return AlertDialog(
                        title: const Text('Confirm Removal'),
                        content: Text('Are you sure you want to remove "${item.foodName}" from expiry tracking? This will permanently delete this specific batch entry.'),
                        actions: <Widget>[
                          TextButton(
                            child: const Text('Cancel'),
                            onPressed: () => Navigator.of(dialogContext).pop(false),
                          ),
                          TextButton(
                            child: Text('Remove', style: TextStyle(color: Colors.red.shade700)),
                            onPressed: () => Navigator.of(dialogContext).pop(true),
                          ),
                        ],
                      );
                    },
                  );
                  if (confirmed == true) {
                    bool success = await _removeItemFromTrackingApi(item.expiryId);
                    if (!mounted) return;
                    if (success) {
                      ScaffoldMessenger.of(sheetContext).showSnackBar(SnackBar(content: Text('${item.foodName} removed from tracking.')));
                      _fetchExpiryAlerts(showLoading: false);
                    } else {
                      ScaffoldMessenger.of(sheetContext).showSnackBar(SnackBar(content: Text('Failed to remove ${item.foodName}.')));
                    }
                  }
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildActionListTile({required IconData icon, required String text, required Color color, required VoidCallback onTap, bool isDestructive = false}) {
    return ListTile(
      leading: Icon(icon, color: color, size: 26),
      title: Text(text, style: TextStyle(fontSize: 16, fontWeight: isDestructive ? FontWeight.w600 : FontWeight.normal, color: isDestructive ? Colors.red.shade700 : Colors.black87)),
      onTap: onTap,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      dense: true,
    );
  }
}