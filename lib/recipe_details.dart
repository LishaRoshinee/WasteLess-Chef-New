import 'package:flutter/material.dart';
import 'package:waste_less_chef/sidebar.dart';
import 'bottom_bar.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:waste_less_chef/session_manager.dart';
import 'dart:convert';
import 'package:waste_less_chef/rewards_page.dart';
import 'package:another_flushbar/flushbar.dart'; // Import for Flushbar

class RecipeDetailsScreen extends StatefulWidget {
  final Map<String, dynamic> recipe;
  final VoidCallback? onStatusUpdated; // This callback can be used to refresh previous screen

  const RecipeDetailsScreen({
    super.key,
    required this.recipe,
    this.onStatusUpdated,
  });

  @override
  State<RecipeDetailsScreen> createState() => _RecipeDetailsScreenState();
}

class _RecipeDetailsScreenState extends State<RecipeDetailsScreen> {
  List<Map<String, dynamic>> _recipeIngredients = [];
  bool _isLoadingIngredients = true;
  bool _isLoadingStatus = true;

  // Status state variables
  String _usageStatus = 'Unused'; // Can be 'Unused' or 'Used'

  List<String> foodNames = [];

  @override
  void initState() {
    super.initState();
    foodNames = (widget.recipe['selected_food_names'] as List<dynamic>?)
        ?.map((e) => e.toString())
        .toList() ??
        [];
    _loadInitialStatusAndIngredients();
  }

  Future<void> _loadInitialStatusAndIngredients() async {
    if(mounted) setState(() => _isLoadingStatus = true);
    await _loadInitialRecipeStatus();
    await _loadIngredients(); // Ingredients loading can happen in parallel or after
    if(mounted) setState(() => _isLoadingStatus = false);
  }


  Future<void> _loadInitialRecipeStatus() async {
    try {
      String? serverIp = dotenv.env['ENVIRONMENT'] == 'dev'
          ? dotenv.env['DB_HOST_EMU']
          : dotenv.env['DB_HOST_IP'];

      final userId = SessionManager.getUserId();
      final recipeId = widget.recipe['RecipeID'] is String
          ? int.tryParse(widget.recipe['RecipeID'] ?? '0') ?? 0
          : widget.recipe['RecipeID'] as int? ?? 0;

      if (recipeId == 0 || userId == null) {
        print('Error: Invalid RecipeID or UserID for loading status.');
        if (mounted) {
          setState(() {
            _usageStatus = 'Unused';
          });
        }
        return;
      }

      // Assumes get_recipe_status.php returns recipe_status (usage)
      String url =
          "http://$serverIp/waste_less_chef/get_recipe_status.php?user_id=$userId&recipe_id=$recipeId";
      final response = await http.get(Uri.parse(url));

      if (response.statusCode == 200) {
        final Map<String, dynamic> data = json.decode(response.body);
        if (data['status'] == 'success' && data['data'] != null) {
          if (mounted) {
            setState(() {
              _usageStatus = data['data']['recipe_status'] ?? 'Unused';
              if (_usageStatus != 'Used' && _usageStatus != 'Unused') {
                _usageStatus = 'Unused'; // Default if invalid value
              }
            });
          }
        } else {
          print('Error in status response data: ${data['message'] ?? 'Unknown error'}');
          if (mounted) setState(() { _usageStatus = 'Unused'; });
        }
      } else {
        print('Error loading initial status: HTTP ${response.statusCode}');
        if (mounted) setState(() { _usageStatus = 'Unused'; });
      }
    } catch (e) {
      print('Error loading initial status: $e');
      if (mounted) setState(() { _usageStatus = 'Unused'; });
    }
  }

  Future<void> _loadIngredients() async {
    if (mounted) {
      setState(() {
        _isLoadingIngredients = true;
      });
    }
    try {
      String? serverIp = dotenv.env['ENVIRONMENT'] == 'dev'
          ? dotenv.env['DB_HOST_EMU']
          : dotenv.env['DB_HOST_IP'];

      final recipeId = widget.recipe['RecipeID'] is String
          ? int.tryParse(widget.recipe['RecipeID'] ?? '0') ?? 0
          : widget.recipe['RecipeID'] as int? ?? 0;

      if (recipeId == 0) {
        throw Exception('Invalid Recipe ID for loading ingredients');
      }

      final url = Uri.parse(
          "http://$serverIp/waste_less_chef/get_recipe_ingredients.php?recipe_id=$recipeId");
      final response = await http.get(url);

      if (response.statusCode == 200) {
        final Map<String, dynamic> data = json.decode(response.body);
        if (data['status'] == 'success' && data['data'] is List) {
          final List<dynamic> ingredientsData = data['data'];
          if (mounted) {
            setState(() {
              _recipeIngredients = ingredientsData
                  .map((item) => Map<String, dynamic>.from(item))
                  .toList();
              _isLoadingIngredients = false;
            });
          }
        } else {
          throw Exception(data['message'] ?? 'Failed to load ingredients data');
        }
      } else {
        throw Exception('Failed to load ingredients: HTTP ${response.statusCode}');
      }
    } catch (e) {
      print('Error loading ingredients: $e');
      if (mounted) {
        _showFlushbar(context, 'Error loading ingredients: $e', Colors.redAccent);
        setState(() {
          _isLoadingIngredients = false;
          _recipeIngredients = [];
        });
      }
    }
  }

  // --- MODIFIED FUNCTION ---
  Future<void> _updateUsageStatus(String newStatus) async {
    try {
      String? serverIp = dotenv.env['ENVIRONMENT'] == 'dev'
          ? dotenv.env['DB_HOST_EMU']
          : dotenv.env['DB_HOST_IP'];

      final userIdStr = SessionManager.getUserId();
      final recipeId = widget.recipe['RecipeID'] is String
          ? int.tryParse(widget.recipe['RecipeID'] ?? '0') ?? 0
          : widget.recipe['RecipeID'] as int? ?? 0;

      if (recipeId == 0 || userIdStr == null) {
        throw Exception('Invalid Recipe ID or User ID');
      }
      final userId = int.tryParse(userIdStr);
      if (userId == null) {
        throw Exception('Invalid User ID format');
      }

      Map<String, dynamic> body = {
        'user_id': userId.toString(),
        'recipe_id': recipeId.toString(),
        'status': newStatus,
      };

      if (newStatus == 'Used') {
        final selectedFoodNames = widget.recipe['selected_food_names'] as List<dynamic>? ?? [];
        body['food_names'] = json.encode(selectedFoodNames);
      }

      final response = await http.post(
        Uri.parse("http://$serverIp/waste_less_chef/update_recipe_status.php"),
        body: body,
      );

      if (!mounted) return;

      final data = json.decode(response.body);

      // Check for success (HTTP 200 and success status in body)
      if (response.statusCode == 200 && data['status'] == 'success') {
        String successMessage = 'Status updated to $newStatus';
        if (newStatus == 'Used') {
          successMessage = 'Status updated to Used. You earned 3 points!';
        }
        _showFlushbar(context, successMessage, Colors.green);

        if (widget.onStatusUpdated != null) {
          widget.onStatusUpdated!();
        }

        if (newStatus == 'Used') {
          RewardsPage.awardPoints(
            context, userId, 'RecipeUsed', 3, relatedId: recipeId,
          );
        }
      } else {
        // If not successful, throw an exception with the server's message.
        // This will be caught by the catch block below.
        throw Exception(data['message'] ?? 'Failed to update status. Please try again.');
      }
    } catch (e) {
      // The catch block now gets a more descriptive error message.
      String errorMessage = e.toString();
      // Clean up the "Exception: " prefix if it exists.
      if (errorMessage.startsWith('Exception: ')) {
        errorMessage = errorMessage.substring(11);
      }

      print("Error updating status: $errorMessage");
      if (mounted) {
        _showFlushbar(context, errorMessage, Colors.redAccent);
        // Re-fetch to revert the UI on failure
        _loadInitialRecipeStatus();
      }
    }
  }
  // --- END OF MODIFICATION ---

  void _setUsageStatus(String newUsage) {
    if (!mounted || _usageStatus == newUsage) return; // No change if already set

    final String oldUsageStatus = _usageStatus;
    setState(() {
      _usageStatus = newUsage;
    });
    _updateUsageStatus(newUsage).catchError((e){
      if(mounted) setState(() => _usageStatus = oldUsageStatus); // Revert on error
    });
  }


  String _formatIngredient(Map<String, dynamic> ingredient) {
    String name = ingredient['Ingredient_Name'] ?? 'Unknown Ingredient';
    dynamic quantity = ingredient['Quantity'];
    String? unit = ingredient['Unit'];
    String quantityStr = '';
    if (quantity != null) {
      try {
        double qtyValue = double.parse(quantity.toString());
        if (qtyValue == 0.5) quantityStr = '½';
        else if (qtyValue == 0.25) quantityStr = '¼';
        else if (qtyValue == 0.75) quantityStr = '¾';
        else if (qtyValue == 0.33 || qtyValue == 0.34) quantityStr = '⅓';
        else if (qtyValue == 0.66 || qtyValue == 0.67) quantityStr = '⅔';
        else if (qtyValue == qtyValue.toInt().toDouble()) quantityStr = qtyValue.toInt().toString();
        else quantityStr = qtyValue.toStringAsFixed(2);
      } catch (e) {
        quantityStr = quantity.toString();
      }
    }
    String unitStr = unit != null && unit.isNotEmpty ? ' $unit' : '';
    if (quantityStr.isEmpty && (unitStr.isEmpty || unit == 'to taste')) {
      return name + (unit == 'to taste' ? ' (to taste)' : '');
    }
    return '$quantityStr$unitStr $name'.trim();
  }

  void _showFlushbar(BuildContext context, String message, Color color, {Duration? duration = const Duration(seconds: 4)}) {
    if (!Navigator.of(context).mounted) return;

    Flushbar(
      message: message,
      duration: duration,
      flushbarPosition: FlushbarPosition.TOP,
      backgroundColor: color,
      margin: const EdgeInsets.all(10),
      borderRadius: BorderRadius.circular(8),
      isDismissible: duration != null,
      showProgressIndicator: duration == null,
      progressIndicatorBackgroundColor: Colors.white,
    ).show(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      drawer: Sidebar(),
      appBar: AppBar(
        backgroundColor: const Color(0xFF5A8F7B),
        title: Text(
          widget.recipe['Recipe_Name'] ?? 'Recipe Details',
          style: const TextStyle(
              fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white),
        ),
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: _isLoadingStatus
          ? const Center(child: CircularProgressIndicator(color: Color(0xFF5A8F7B)))
          : SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: widget.recipe['image_url'] != null &&
                  widget.recipe['image_url'].isNotEmpty
                  ? Image.network(
                widget.recipe['image_url'],
                height: 200,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => Container(
                  height: 200,
                  color: Colors.grey[200],
                  child: const Icon(Icons.fastfood, size: 50),
                ),
                loadingBuilder: (BuildContext context, Widget child, ImageChunkEvent? loadingProgress) {
                  if (loadingProgress == null) return child;
                  return Container(
                    height: 200,
                    color: Colors.grey[200],
                    child: Center(
                      child: CircularProgressIndicator(
                        value: loadingProgress.expectedTotalBytes != null
                            ? loadingProgress.cumulativeBytesLoaded / loadingProgress.expectedTotalBytes!
                            : null,
                        color: const Color(0xFF5A8F7B),
                      ),
                    ),
                  );
                },
              )
                  : Container(
                height: 200,
                color: Colors.grey[200],
                child: const Icon(Icons.fastfood, size: 50),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _buildMetadataItem(Icons.timer,
                    '${widget.recipe['TotalTime'] ?? 'N/A'} min'),
                _buildMetadataItem(Icons.people,
                    '${widget.recipe['Servings'] ?? 'N/A'} servings'),
                _buildMetadataItem(Icons.local_fire_department,
                    '${widget.recipe['Calories'] ?? 'N/A'} kcal'),
              ],
            ),
            const SizedBox(height: 20),
            const Text('Ingredients',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            _isLoadingIngredients
                ? const Center(child: CircularProgressIndicator(color: Color(0xFF5A8F7B)))
                : _recipeIngredients.isEmpty
                ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 4.0),
              child: Text('No ingredients listed.'),
            )
                : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: _recipeIngredients.map((ingredient) => Padding(
                padding:
                const EdgeInsets.symmetric(vertical: 4.0),
                child: Text('• ${_formatIngredient(ingredient)}'),
              )).toList(),
            ),
            const SizedBox(height: 20),
            const Text('Instructions',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            Text(widget.recipe['Instructions'] ?? 'No instructions provided'),
            const SizedBox(height: 20),
            const Text('Nutrition Facts (per serving)',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            _buildNutritionTable(),
            const SizedBox(height: 30),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                // Usage Status Buttons (Mutually Exclusive)
                _buildStatusButton(
                  label: 'Unused',
                  icon: Icons.radio_button_unchecked, // Or Icons.undo
                  isSelected: _usageStatus == 'Unused',
                  onTap: () => _setUsageStatus('Unused'),
                ),
                const SizedBox(width: 8),
                _buildStatusButton(
                  label: 'Used',
                  icon: Icons.check_circle_outline, // Or Icons.check_circle
                  isSelected: _usageStatus == 'Used',
                  onTap: () => _setUsageStatus('Used'),
                ),
              ],
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
      bottomNavigationBar: BottomBar(),
    );
  }

  Widget _buildMetadataItem(IconData icon, String text) {
    return Column(
      children: [
        Icon(icon, size: 30),
        const SizedBox(height: 4),
        Text(text),
      ],
    );
  }

  Widget _buildNutritionTable() {
    String formatValue(dynamic value) {
      if (value == null) return 'N/A';
      if (value is num) {
        if (value == value.toInt()) {
          return value.toInt().toString();
        } else {
          return value.toStringAsFixed(1);
        }
      }
      return value.toString();
    }

    return Table(
      border: TableBorder.all(color: Colors.grey),
      columnWidths: const {
        0: IntrinsicColumnWidth(),
        1: FlexColumnWidth(),
      },
      children: [
        _buildNutritionRow('Calories', formatValue(widget.recipe['Calories'])),
        _buildNutritionRow('Fat', formatValue(widget.recipe['Fat'])),
        _buildNutritionRow('Carbs', formatValue(widget.recipe['Carbs'])),
        _buildNutritionRow('Protein', formatValue(widget.recipe['Protein'])),
      ],
    );
  }

  TableRow _buildNutritionRow(String label, String value) {
    const cellPadding = EdgeInsets.all(8.0);
    return TableRow(
      children: [
        Padding(
          padding: cellPadding,
          child: Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
        Padding(
          padding: cellPadding,
          child: Text(value),
        ),
      ],
    );
  }

  Widget _buildStatusButton({
    required String label,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    Color selectedColor = const Color(0xFF5A8F7B);
    Color unselectedColor = Colors.grey[300]!;
    Color selectedTextColor = Colors.white;
    Color unselectedTextColor = Colors.black87;

    return Expanded( // Ensure buttons take available space
      child: ElevatedButton.icon(
        style: ElevatedButton.styleFrom(
          backgroundColor: isSelected ? selectedColor : unselectedColor,
          foregroundColor: isSelected ? selectedTextColor : unselectedTextColor,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12), // Adjusted padding
        ),
        onPressed: onTap,
        icon: Icon(icon, size: 20), // Adjusted icon size
        label: Text(label, style: const TextStyle(fontSize: 13)), // Adjusted font size
      ),
    );
  }
}