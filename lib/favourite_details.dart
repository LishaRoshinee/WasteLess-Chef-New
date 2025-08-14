// favourite_details.dart
import 'package:flutter/material.dart';
import 'package:waste_less_chef/sidebar.dart';
import 'bottom_bar.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

class FavouriteDetailsScreen extends StatefulWidget {
  final Map<String, dynamic> recipe;

  const FavouriteDetailsScreen({
    super.key,
    required this.recipe,
  });

  @override
  State<FavouriteDetailsScreen> createState() => _FavouriteDetailsScreenState();
}

class _FavouriteDetailsScreenState extends State<FavouriteDetailsScreen> {
  List<Map<String, dynamic>> _recipeIngredients = [];
  bool _isLoadingIngredients = true;

  @override
  void initState() {
    super.initState();
    _loadIngredients();
  }

  Future<void> _loadIngredients() async {
    if (!mounted) return;
    setState(() => _isLoadingIngredients = true);

    try {
      String? serverIp = dotenv.env['ENVIRONMENT'] == 'dev'
          ? dotenv.env['DB_HOST_EMU']
          : dotenv.env['DB_HOST_IP'];

      // Safely parse the RecipeID, whether it's a String or an int
      final recipeId = int.tryParse(widget.recipe['RecipeID'].toString()) ?? 0;

      if (recipeId == 0) throw Exception('Invalid Recipe ID');

      final url = Uri.parse("http://$serverIp/waste_less_chef/get_recipe_ingredients.php?recipe_id=$recipeId");
      final response = await http.get(url);

      if (response.statusCode == 200) {
        final Map<String, dynamic> data = json.decode(response.body);
        if (data['status'] == 'success' && data['data'] is List) {
          if (mounted) {
            setState(() {
              _recipeIngredients = (data['data'] as List).map((item) => Map<String, dynamic>.from(item)).toList();
            });
          }
        } else {
          throw Exception(data['message'] ?? 'Failed to load ingredients data');
        }
      } else {
        throw Exception('Failed to load ingredients: HTTP ${response.statusCode}');
      }
    } catch (e) {
      if(mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Error loading ingredients: $e'))
        );
      }
    } finally {
      if(mounted) {
        setState(() => _isLoadingIngredients = false);
      }
    }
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      drawer: Sidebar(),
      appBar: AppBar(
        backgroundColor: const Color(0xFF5A8F7B),
        title: Text(
          widget.recipe['Recipe_Name'] ?? 'Recipe Details',
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white),
        ),
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: widget.recipe['image_url'] != null && widget.recipe['image_url'].isNotEmpty
                  ? Image.network(
                  widget.recipe['image_url'],
                  height: 200,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) =>
                      Container(height: 200, color: Colors.grey[200], child: const Icon(Icons.fastfood, size: 50)),
                  loadingBuilder: (context, child, loadingProgress) {
                    if (loadingProgress == null) return child;
                    return Container(
                        height: 200,
                        color: Colors.grey[200],
                        child: Center(
                            child: CircularProgressIndicator(
                                value: loadingProgress.expectedTotalBytes != null
                                    ? loadingProgress.cumulativeBytesLoaded / loadingProgress.expectedTotalBytes!
                                    : null,
                                color: const Color(0xFF5A8F7B)
                            )
                        )
                    );
                  }
              )
                  : Container(height: 200, color: Colors.grey[200], child: const Icon(Icons.fastfood, size: 50)),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _buildMetadataItem(Icons.timer, '${widget.recipe['TotalTime'] ?? 'N/A'} min'),
                _buildMetadataItem(Icons.people, '${widget.recipe['Servings'] ?? 'N/A'} servings'),
                _buildMetadataItem(Icons.local_fire_department, '${widget.recipe['Calories'] ?? 'N/A'} kcal'),
              ],
            ),
            const SizedBox(height: 20),
            const Text('Ingredients', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            _isLoadingIngredients
                ? const Center(child: CircularProgressIndicator(color: Color(0xFF5A8F7B)))
                : _recipeIngredients.isEmpty
                ? const Text('No ingredients listed.')
                : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: _recipeIngredients.map((ing) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4.0),
                child: Text('• ${_formatIngredient(ing)}'),
              )).toList(),
            ),
            const SizedBox(height: 20),
            const Text('Instructions', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            Text(widget.recipe['Instructions'] ?? 'No instructions provided'),
            const SizedBox(height: 20),
            const Text('Nutrition Facts (per serving)', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            _buildNutritionTable(),
            const SizedBox(height: 30),
            // REMOVED: The "Used" and "Unused" buttons were here.
          ],
        ),
      ),
      bottomNavigationBar: BottomBar(),
    );
  }

  Widget _buildMetadataItem(IconData icon, String text) => Column(
    children: [Icon(icon, size: 30), const SizedBox(height: 4), Text(text)],
  );

  Widget _buildNutritionTable() {
    String formatValue(dynamic val) => val == null ? 'N/A' : (val is num && val != val.toInt() ? val.toStringAsFixed(1) : val.toString());
    return Table(
      border: TableBorder.all(color: Colors.grey),
      columnWidths: const {0: IntrinsicColumnWidth(), 1: FlexColumnWidth()},
      children: [
        _buildNutritionRow('Calories', formatValue(widget.recipe['Calories'])),
        _buildNutritionRow('Fat', formatValue(widget.recipe['Fat'])),
        _buildNutritionRow('Carbs', formatValue(widget.recipe['Carbs'])),
        _buildNutritionRow('Protein', formatValue(widget.recipe['Protein'])),
      ],
    );
  }

  TableRow _buildNutritionRow(String label, String value) => TableRow(
    children: [
      Padding(padding: const EdgeInsets.all(8.0), child: Text(label, style: const TextStyle(fontWeight: FontWeight.bold))),
      Padding(padding: const EdgeInsets.all(8.0), child: Text(value)),
    ],
  );
}