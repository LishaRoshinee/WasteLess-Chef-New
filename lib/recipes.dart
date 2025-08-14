// recipes.dart
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:intl/intl.dart';
import 'package:http/http.dart' as http;
import 'package:waste_less_chef/home.dart';
import 'package:waste_less_chef/recipe_details.dart';
import 'package:waste_less_chef/session_manager.dart';
import 'bottom_bar.dart';
import 'sidebar.dart';
import 'dart:convert';
import 'all_recipes.dart';
import 'string_utils.dart';

class RecipesScreen extends StatefulWidget {
  const RecipesScreen({super.key});

  @override
  _RecipesScreenState createState() => _RecipesScreenState();
}

class _RecipesScreenState extends State<RecipesScreen> {
  DateTime _currentDate = DateTime.now();
  late DateTime _selectedDate;
  Map<DateTime, List<Map<String, dynamic>>> _expiryItems = {};
  bool _isLoading = true;
  List<Map<String, dynamic>> _selectedItems = [];
  List<String> _searchTermsForChips = [];
  String? _selectedSearchTerm;
  List<Map<String, dynamic>> _recipeResults = [];

  @override
  void initState() {
    super.initState();
    _selectedDate = DateTime(_currentDate.year, _currentDate.month, _currentDate.day);
    _loadAndFetch();
  }

  Future<void> _loadAndFetch() async {
    await dotenv.load(fileName: ".env");
    _fetchExpiryData();
  }

  Future<void> _fetchExpiryData() async {
    setState(() => _isLoading = true);
    final userId = SessionManager.getUserId();
    if (userId == null) {
      setState(() => _isLoading = false);
      return;
    }
    try {
      String? serverIp = dotenv.env['ENVIRONMENT'] == 'dev'
          ? dotenv.env['DB_HOST_EMU']
          : dotenv.env['DB_HOST_IP'];
      String url = "http://$serverIp/waste_less_chef/get_expiry_items.php?user_id=$userId";
      final response = await http.get(Uri.parse(url));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        Map<DateTime, List<Map<String, dynamic>>> tempMap = {};
        for (var item in data) {
          DateTime expiryDateKey = DateTime.parse(item['Expiry_Date']).toLocal();
          expiryDateKey = DateTime(expiryDateKey.year, expiryDateKey.month, expiryDateKey.day);
          tempMap.putIfAbsent(expiryDateKey, () => []).add(item);
        }
        if (mounted) {
          setState(() {
            _expiryItems = tempMap;
            _isLoading = false;
            // On initial load, auto-select items for the current date without showing dialog
            _updateSelectedItemsForCalendarDate(_selectedDate, fromUserTap: false);
          });
        }
      } else { throw Exception('Failed to load expiry data'); }
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _fetchSearchTermsFromAPI() async {
    if (_selectedItems.isEmpty) {
      setState(() {
        _searchTermsForChips = [];
        _selectedSearchTerm = null;
        _recipeResults = [];
      });
      return;
    }

    setState(() => _isLoading = true);

    try {
      final itemNames = _selectedItems.map((item) => item['Name'] as String).join(',');
      String? serverIp = dotenv.env['ENVIRONMENT'] == 'dev'
          ? dotenv.env['DB_HOST_EMU']
          : dotenv.env['DB_HOST_IP'];
      String url = "http://$serverIp/waste_less_chef/get_search_terms.php?selected_items=${Uri.encodeComponent(itemNames)}";
      final response = await http.get(Uri.parse(url));

      if(mounted) {
        if (response.statusCode == 200) {
          final List<dynamic> termsData = json.decode(response.body);
          final newSearchTerms = termsData.map((term) => term.toString()).toList();

          setState(() {
            _searchTermsForChips = newSearchTerms;
            _selectedSearchTerm = newSearchTerms.isNotEmpty ? newSearchTerms.first : null;
            _recipeResults = [];
            _isLoading = false;
          });
        } else {
          throw Exception('Failed to load search terms');
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Error fetching search terms: $e'))
        );
      }
    }
  }

  void _updateSelectedItemsForCalendarDate(DateTime date, {bool fromUserTap = false}) {
    final today = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
    if (date.isBefore(today)) {
      setState(() {
        _selectedItems = [];
        _searchTermsForChips = [];
        _selectedSearchTerm = null;
        _recipeResults = [];
      });
      return;
    }
    setState(() => _selectedDate = date);

    final itemsOnThisDate = _expiryItems[date] ?? [];

    if (fromUserTap && itemsOnThisDate.isNotEmpty) {
      _showExpiryItemsDialog(date);
    } else {
      setState(() {
        // Auto-select ALL items on this date for initial load (or clear if none)
        _selectedItems = itemsOnThisDate.isNotEmpty ? List.from(itemsOnThisDate) : [];
        _fetchSearchTermsFromAPI();
      });
    }
  }

  // --- MODIFIED FOR SINGLE SELECTION (RADIO BUTTONS) ---
  void _showExpiryItemsDialog(DateTime date) {
    final itemsOnThisDate = _expiryItems[date] ?? [];
    // State for the dialog: holds the single selected item, if any.
    Map<String, dynamic>? tempDialogSelection;

    // Pre-select an item if one is already selected from this date
    if (_selectedItems.isNotEmpty) {
      final currentlySelectedItem = _selectedItems.first;
      final itemDate = DateTime.parse(currentlySelectedItem['Expiry_Date']).toLocal();
      final normalizedItemDate = DateTime(itemDate.year, itemDate.month, itemDate.day);
      if (normalizedItemDate.isAtSameMomentAs(date)) {
        tempDialogSelection = currentlySelectedItem;
      }
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext sbfContext, StateSetter dialogSetState) => AlertDialog(
          title: Text('Expiring on ${DateFormat('MMM d, y').format(date)}'),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // MODIFIED: Text changed to singular
                const Text('Select an item for recipe search:'),
                const SizedBox(height: 10),
                if (itemsOnThisDate.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8.0),
                    child: Text("No items expiring on this date."),
                  )
                else
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: itemsOnThisDate.length,
                      itemBuilder: (context, index) {
                        final item = itemsOnThisDate[index];
                        // MODIFIED: Using RadioListTile for single selection
                        return Card(
                          color: tempDialogSelection?['ExpiryID'] == item['ExpiryID']
                              ? Colors.blue[50]
                              : null,
                          child: RadioListTile<int>(
                            title: Text(item['Name']),
                            subtitle: Text('Quantity: ${item['Quantity']}'),
                            // The value this radio button represents
                            value: item['ExpiryID'],
                            // The currently selected radio button's value in the group
                            groupValue: tempDialogSelection?['ExpiryID'],
                            // When this radio button is tapped
                            onChanged: (int? value) {
                              dialogSetState(() {
                                tempDialogSelection = item;
                              });
                            },
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                setState(() {
                  // MODIFIED: Update the main selection list. It will have 0 or 1 item.
                  if (tempDialogSelection != null) {
                    _selectedItems = [tempDialogSelection!];
                  } else {
                    _selectedItems = [];
                  }
                  _fetchSearchTermsFromAPI();
                });
                Navigator.pop(dialogContext);
              },
              child: const Text('OK'),
            ),
          ],
        ),
      ),
    );
  }
  // --- END OF MODIFICATION ---

  Future<void> _searchRecipes() async {
    if (_selectedSearchTerm == null || _selectedSearchTerm!.isEmpty) return;
    setState(() { _isLoading = true; _recipeResults = []; });
    try {
      String? serverIp = dotenv.env['ENVIRONMENT'] == 'dev' ? dotenv.env['DB_HOST_EMU'] : dotenv.env['DB_HOST_IP'];
      String searchTermParam = Uri.encodeComponent(_selectedSearchTerm!);
      String url = "http://$serverIp/waste_less_chef/search_recipes.php?term=$searchTermParam";

      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200) {
        if(mounted) setState(() { _recipeResults = List<Map<String, dynamic>>.from(json.decode(response.body)); _isLoading = false; });
      } else { throw Exception('Failed to load recipes'); }
    } catch (e) {
      if(mounted) setState(() => _isLoading = false);
    }
  }

  void _previousMonth() { final now = DateTime.now(); final firstDayOfCurrentMonth = DateTime(now.year, now.month, 1); final prospectivePreviousMonth = DateTime(_currentDate.year, _currentDate.month - 1, 1); if (prospectivePreviousMonth.isBefore(firstDayOfCurrentMonth)) return; setState(() => _currentDate = prospectivePreviousMonth); }
  void _nextMonth() => setState(() => _currentDate = DateTime(_currentDate.year, _currentDate.month + 1, 1));
  List<TableRow> _buildCalendarRows() { final firstDayOfMonth = DateTime(_currentDate.year, _currentDate.month, 1); final lastDayOfMonth = DateTime(_currentDate.year, _currentDate.month + 1, 0); final startingWeekday = firstDayOfMonth.weekday % 7; final totalDays = lastDayOfMonth.day; final today = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day); List<TableRow> rows = [const TableRow(children: [_CalendarCell('SUN', isHeader: true),_CalendarCell('MON', isHeader: true),_CalendarCell('TUE', isHeader: true),_CalendarCell('WED', isHeader: true),_CalendarCell('THU', isHeader: true),_CalendarCell('FRI', isHeader: true),_CalendarCell('SAT', isHeader: true)])]; List<Widget> currentRowChildren = []; for (int i = 0; i < startingWeekday; i++) { currentRowChildren.add(const _CalendarCell('')); } for (int day = 1; day <= totalDays; day++) { final dateInCell = DateTime(_currentDate.year, _currentDate.month, day); final isPastDate = dateInCell.isBefore(today); final hasExpiryItems = _expiryItems.containsKey(dateInCell) && _expiryItems[dateInCell]!.isNotEmpty; currentRowChildren.add(GestureDetector(onTap: () { if (isPastDate) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Cannot select past dates. These items have expired.'))); return; } _updateSelectedItemsForCalendarDate(dateInCell, fromUserTap: true); }, child: _CalendarCell(day.toString(), isToday: dateInCell.isAtSameMomentAs(today), hasExpiryItems: hasExpiryItems, isSelected: dateInCell.isAtSameMomentAs(_selectedDate), isPast: isPastDate))); if (currentRowChildren.length == 7) { rows.add(TableRow(children: List.from(currentRowChildren))); currentRowChildren = []; } } if (currentRowChildren.isNotEmpty) { while (currentRowChildren.length < 7) { currentRowChildren.add(const _CalendarCell('')); } rows.add(TableRow(children: List.from(currentRowChildren))); } return rows; }
  void _showRecipeDetails(Map<String, dynamic> recipe) { Navigator.push(context, MaterialPageRoute(builder: (context) => RecipeDetailsScreen( recipe: {...recipe, 'selected_food_names': _selectedItems.map((item) => item['Name'] as String).toList()}, onStatusUpdated: () => _fetchExpiryData(), ))).then((_) { if (_selectedSearchTerm != null) setState(() {}); }); }
  @override Widget build(BuildContext context) { final now = DateTime.now(); final firstDayOfCurrentMonth = DateTime(now.year, now.month, 1); final isPreviousMonthEnabled = !_currentDate.isAtSameMomentAs(firstDayOfCurrentMonth); return Scaffold( backgroundColor: Colors.white, drawer: Sidebar(), appBar: AppBar( backgroundColor: const Color(0xFF5A8F7B), title: const Text('RECIPES', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white)), leading: IconButton(icon: const Icon(Icons.arrow_back, color: Colors.white), onPressed: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (context) => const HomeScreen()))), ), body: Builder(builder: (context) { if (_isLoading && _expiryItems.isEmpty) return const Center(child: CircularProgressIndicator()); return SingleChildScrollView(child: Padding(padding: const EdgeInsets.all(16.0), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [ Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [ IconButton(icon: Icon(Icons.chevron_left, color: isPreviousMonthEnabled ? Colors.black : Colors.grey), onPressed: isPreviousMonthEnabled ? _previousMonth : null), Text(DateFormat('MMM, y').format(_currentDate), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)), IconButton(icon: const Icon(Icons.chevron_right), onPressed: _nextMonth), ]), const SizedBox(height: 16), Table(border: TableBorder.all(color: Colors.grey), children: _buildCalendarRows()), const Divider(thickness: 2), if (_searchTermsForChips.isNotEmpty) ...[ const Text('Choose a Search Term:', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)), Wrap(spacing: 8, runSpacing: 4, children: _searchTermsForChips.map((term) => ChoiceChip( label: Text(term.toTitleCase()), selected: _selectedSearchTerm == term, selectedColor: Theme.of(context).primaryColorLight.withOpacity(0.5), labelStyle: TextStyle(color: _selectedSearchTerm == term ? Theme.of(context).primaryColorDark : Colors.black87), onSelected: (bool selected) => setState(() { if (selected) { _selectedSearchTerm = term; _recipeResults = []; } }), )).toList()), const SizedBox(height: 10), ], Center(child: ElevatedButton( onPressed: _selectedSearchTerm != null && _selectedSearchTerm!.isNotEmpty ? _searchRecipes : null, style: ElevatedButton.styleFrom( backgroundColor: _selectedSearchTerm != null && _selectedSearchTerm!.isNotEmpty ? Theme.of(context).primaryColor : Colors.grey[300], foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)), ), child: const Text('Search Recipes'), )), const Divider(thickness: 2), Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [ const Text('Recipe Suggestions', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)), if (_recipeResults.isNotEmpty) TextButton(onPressed: () { Navigator.push(context, MaterialPageRoute(builder: (context) => AllRecipes( recipes: _recipeResults, originalSelectedItems: _selectedItems, searchTermsForFilter: _selectedSearchTerm != null ? [_selectedSearchTerm!] : [], ))).then((_) => setState(() {})); }, child: const Text('See all')), ]), const SizedBox(height: 8), ..._buildRecipeCards(), ]))); }), bottomNavigationBar: BottomBar(), ); }
  List<Widget> _buildRecipeCards() { if (_isLoading) return [const Center(child: CircularProgressIndicator())]; if (_recipeResults.isEmpty) return [Center(child: Padding(padding: const EdgeInsets.all(16.0), child: Text( _selectedItems.isEmpty ? 'Select a date from the calendar to choose an item and generate recipe ideas.' : (_searchTermsForChips.isEmpty ? 'Could not generate search terms from the selected item.' : 'No recipes found for "${_selectedSearchTerm?.toTitleCase()}". Try a different term.'), textAlign: TextAlign.center, )))]; final displayedRecipes = _recipeResults.take(4).toList(); return [GridView.builder( shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, crossAxisSpacing: 8.0, mainAxisSpacing: 8.0, childAspectRatio: 0.8), itemCount: displayedRecipes.length, itemBuilder: (context, index) { final recipe = displayedRecipes[index]; return _RecipeCard(title: recipe['Recipe_Name'], imageUrl: recipe['image_url'], recipeData: recipe, onTap: () => _showRecipeDetails(recipe)); }, )]; }
}
class _CalendarCell extends StatelessWidget { final String text; final bool isHeader; final bool isToday; final bool hasExpiryItems; final bool isSelected; final bool isPast; const _CalendarCell(this.text, {this.isHeader = false, this.isToday = false, this.hasExpiryItems = false, this.isSelected = false, this.isPast = false}); @override Widget build(BuildContext context) { Color textColor = isHeader ? Colors.blueGrey[700]! : (isPast ? Colors.grey[500]! : Colors.black); return Container( height: 40, alignment: Alignment.center, decoration: BoxDecoration( color: isSelected ? Colors.blue.withOpacity(0.5) : (isToday ? Colors.blue.withOpacity(0.2) : (isPast ? Colors.grey[200] : null)), border: isSelected ? Border.all(color: Colors.blue, width: 2) : (hasExpiryItems && !isHeader && !isPast ? Border.all(color: Colors.red.withOpacity(0.7), width: 1.5) : null), ), child: Stack(alignment: Alignment.center, children: [ Text(text, style: TextStyle(fontWeight: isHeader ? FontWeight.bold : FontWeight.normal, color: textColor, decoration: isPast && hasExpiryItems ? TextDecoration.lineThrough : null)), if (hasExpiryItems && !isHeader && !isPast) Positioned(bottom: 2, child: Container(width: 5, height: 5, decoration: BoxDecoration(color: isSelected ? Colors.white : Colors.red, shape: BoxShape.circle))), ]), ); } }
class _RecipeCard extends StatefulWidget { final String title; final String? imageUrl; final Map<String, dynamic> recipeData; final VoidCallback? onTap; const _RecipeCard({required this.title, required this.recipeData, this.imageUrl, this.onTap}); @override __RecipeCardState createState() => __RecipeCardState(); }
class __RecipeCardState extends State<_RecipeCard> { bool _isFavorite = false; bool _isLoadingStatus = true; @override void initState() { super.initState(); _fetchRecipeFavoriteStatus(); } @override void didUpdateWidget(covariant _RecipeCard oldWidget) { super.didUpdateWidget(oldWidget); if (widget.recipeData['RecipeID'] != oldWidget.recipeData['RecipeID']) _fetchRecipeFavoriteStatus(); } Future<void> _fetchRecipeFavoriteStatus() async { if (!mounted) return; setState(() => _isLoadingStatus = true); final userId = SessionManager.getUserId(); final recipeId = int.tryParse(widget.recipeData['RecipeID'].toString()) ?? 0; if (userId == null || recipeId == 0) { if (mounted) setState(() => _isLoadingStatus = false); return; } try { String? serverIp = dotenv.env['ENVIRONMENT'] == 'dev' ? dotenv.env['DB_HOST_EMU'] : dotenv.env['DB_HOST_IP']; String url = "http://$serverIp/waste_less_chef/get_recipe_status.php?user_id=$userId&recipe_id=$recipeId"; final response = await http.get(Uri.parse(url)); if (response.statusCode == 200) { final data = json.decode(response.body); if (mounted && data['status'] == 'success' && data['data'] != null) { setState(() { _isFavorite = data['data']['is_favorite'] == true; _isLoadingStatus = false; }); } else if (mounted) { setState(() => _isLoadingStatus = false); } } else if (mounted) { setState(() => _isLoadingStatus = false); } } catch (e) { if (mounted) setState(() => _isLoadingStatus = false); } } Future<void> _toggleFavorite() async { final userId = SessionManager.getUserId(); final recipeId = int.tryParse(widget.recipeData['RecipeID'].toString()) ?? 0; if (userId == null || recipeId == 0) return; final bool oldFavoriteStatus = _isFavorite; if (mounted) setState(() => _isFavorite = !_isFavorite); try { String? serverIp = dotenv.env['ENVIRONMENT'] == 'dev' ? dotenv.env['DB_HOST_EMU'] : dotenv.env['DB_HOST_IP']; String url = "http://$serverIp/waste_less_chef/update_recipe_status.php"; final response = await http.post(Uri.parse(url), body: {'user_id': userId.toString(), 'recipe_id': recipeId.toString(), 'status': 'Favourite'}); if (response.statusCode == 200) { final data = json.decode(response.body); if (data['status'] != 'success') if (mounted) setState(() => _isFavorite = oldFavoriteStatus); } else if (mounted) { setState(() => _isFavorite = oldFavoriteStatus); } } catch (e) { if (mounted) setState(() => _isFavorite = oldFavoriteStatus); } } @override Widget build(BuildContext context) => GestureDetector(onTap: widget.onTap, child: Card( margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 4), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)), elevation: 2, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [ Stack(children: [ ClipRRect(borderRadius: const BorderRadius.vertical(top: Radius.circular(10)), child: widget.imageUrl != null && widget.imageUrl!.isNotEmpty ? Image.network(widget.imageUrl!, fit: BoxFit.cover, height: 120, errorBuilder: (c, e, s) => Container(color: Colors.grey[200], height: 120, child: const Icon(Icons.restaurant_menu, size: 40, color: Colors.grey))) : Container(color: Colors.grey[200], height: 120, child: const Icon(Icons.restaurant_menu, size: 40, color: Colors.grey)), ), if (!_isLoadingStatus) Positioned(top: 8, right: 8, child: GestureDetector(onTap: _toggleFavorite, child: Container(padding: const EdgeInsets.all(6), decoration: BoxDecoration(color: Colors.black.withOpacity(0.6), shape: BoxShape.circle), child: Icon(_isFavorite ? Icons.favorite : Icons.favorite_border, color: _isFavorite ? Colors.redAccent : Colors.white, size: 20)))) else if (_isLoadingStatus) Positioned(top: 8, right: 8, child: Container(padding: const EdgeInsets.all(6), decoration: BoxDecoration(color: Colors.black.withOpacity(0.6), shape: BoxShape.circle), child: const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)))), ]), Expanded(child: Padding(padding: const EdgeInsets.all(8.0), child: Text(widget.title.toTitleCase(), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold), maxLines: 2, overflow: TextOverflow.ellipsis))), ]), )); }