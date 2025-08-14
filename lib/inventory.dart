import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:waste_less_chef/home.dart';
import 'add_inventory.dart';
import 'bottom_bar.dart';
import 'inventory_detail.dart'; // Main detail screen
// import 'edit_inventory.dart'; // If you have a separate edit screen different from detail
import 'sidebar.dart';
import 'session_manager.dart';

class InventoryScreen extends StatefulWidget {
  @override
  _InventoryScreenState createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  int _selectedIndex = 1;
  String? username = SessionManager.getUsername() ?? "User";
  String? userID = SessionManager.getUserId();
  List<dynamic> foodItems = [];
  String _selectedCategory = "ALL";
  String _searchQuery = "";
  String? serverIp;
  bool _isDeleting = false; // To show loading indicator during deletion

  @override
  void initState() {
    super.initState();
    loadServerIp();
  }

  Future<void> loadServerIp() async {
    await dotenv.load(fileName: ".env");
    serverIp = dotenv.env['ENVIRONMENT']! == 'dev'
        ? dotenv.env['DB_HOST_EMU']
        : dotenv.env['DB_HOST_IP'];
    fetchFoodItems();
  }

  Future<void> fetchFoodItems() async {
    if (userID == null || serverIp == null) return;
    if (!mounted) return; // Check if the widget is still in the tree

    final url = Uri.parse('http://$serverIp/waste_less_chef/get_inventory.php?userID=$userID');
    try {
      final response = await http.get(url);
      if (!mounted) return;

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data["status"] == "success") {
          setState(() {
            foodItems = data["food_items"];
          });
        } else {
          print("Error fetching items: ${data['message']}");
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Error: ${data['message']}')),
            );
          }
        }
      } else {
        print("Failed to fetch food items. Status code: ${response.statusCode}");
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Server error: ${response.statusCode}')),
          );
        }
      }
    } catch (e) {
      print("Error fetching food items: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Network error: $e')),
        );
      }
    }
  }

  Future<void> _deleteFoodItem(int foodID) async {
    if (userID == null || serverIp == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Cannot delete item: User or Server info missing.')),
      );
      return;
    }
    if (!mounted) return;
    setState(() {
      _isDeleting = true;
    });

    final url = Uri.parse('http://$serverIp/waste_less_chef/delete_inventory_item.php');
    try {
      final response = await http.post(
        url,
        body: {
          'foodID': foodID.toString(),
          'userID': userID!, // Ensure the user owns the item
        },
      );

      if (!mounted) return;
      setState(() {
        _isDeleting = false;
      });

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data["status"] == "success") {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(data['message']), backgroundColor: Colors.green),
          );
          fetchFoodItems(); // Refresh the list
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Error: ${data['message']}')),
          );
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Server error deleting item: ${response.statusCode}')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isDeleting = false;
      });
      print("Error deleting item: $e");
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Network error deleting item: $e')),
      );
    }
  }


  void _showDeleteConfirmationDialog(int foodID, String itemName) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text("Delete Item"),
          content: Text("Are you sure you want to delete '$itemName'? This action cannot be undone."),
          actions: <Widget>[
            TextButton(
              child: Text("Cancel"),
              onPressed: () {
                Navigator.of(context).pop();
              },
            ),
            TextButton(
              child: Text("Delete", style: TextStyle(color: Colors.red)),
              onPressed: () {
                Navigator.of(context).pop(); // Close the dialog
                _deleteFoodItem(foodID);     // Proceed with deletion
              },
            ),
          ],
        );
      },
    );
  }


  List<dynamic> getFilteredItems() {
    Map<String, dynamic> groupedItems = {};
    for (var item in foodItems) {
      String name = item['Name']?.toString() ?? 'Unknown';
      DateTime expiryDate = DateTime.tryParse(item['Expiry_Date']?.toString() ?? '') ?? DateTime(9999);
      if (!groupedItems.containsKey(name) ||
          expiryDate.isBefore(DateTime.tryParse(groupedItems[name]['Expiry_Date']?.toString() ?? '') ?? DateTime(9999))) {
        groupedItems[name] = item;
      }
    }
    List<dynamic> filteredItems = groupedItems.values.toList();
    if (_selectedCategory != "ALL") {
      filteredItems = filteredItems.where((item) =>
      (item['Place_Store']?.toString() ?? '') == _selectedCategory).toList();
    }
    if (_searchQuery.isNotEmpty) {
      filteredItems = filteredItems.where((item) =>
          (item['Name']?.toString() ?? '').toLowerCase().contains(_searchQuery.toLowerCase())).toList();
    }
    return filteredItems;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      drawer: Sidebar(),
      appBar: AppBar(
        backgroundColor: Color(0xFF5A8F7B),
        title: Text('INVENTORY', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white)),
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () {
            Navigator.pushReplacement(context, MaterialPageRoute(builder: (context) => HomeScreen()));
          },
        ),
      ),
      body: Stack( // Use Stack to show loading indicator overlay
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: TextField(
                  onChanged: (value) => setState(() => _searchQuery = value),
                  decoration: InputDecoration(
                      hintText: 'Search name of item',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8.0))),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0),
                child: Wrap(
                  spacing: 8.0, runSpacing: 8.0,
                  children: ['ALL', 'Freezer', 'Pantry', 'Fridge'].map((label) => _buildCategoryChip(label)).toList(),
                ),
              ),
              SizedBox(height: 10),
              Expanded(
                child: getFilteredItems().isEmpty
                    ? Center(child: Text("No food items found", style: TextStyle(fontSize: 16, color: Colors.grey[600])))
                    : ListView.builder(
                  padding: EdgeInsets.all(16),
                  itemCount: getFilteredItems().length,
                  itemBuilder: (context, index) {
                    var item = getFilteredItems()[index];
                    return _buildInventoryItem(
                      item['Name'] ?? 'Unknown Item',
                      "${item['Expiry_Date'] ?? 'N/A'} - ${item['Quantity'] ?? 0} left", // Ensure quantity is not null
                      item['Image'] ?? 'item_image/default.png',
                      item['FoodID'],
                    );
                  },
                ),
              ),
            ],
          ),
          if (_isDeleting) // Show loading indicator
            Container(
              color: Colors.black.withOpacity(0.5),
              child: Center(
                child: CircularProgressIndicator(color: Color(0xFFD4A373)),
              ),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          Navigator.push(context, MaterialPageRoute(builder: (context) => AddInventory()))
              .then((_) => fetchFoodItems());
        },
        backgroundColor: Color(0xFFD4A373),
        child: Icon(Icons.add, color: Colors.white),
        tooltip: 'Add New Item',
      ),
      bottomNavigationBar: BottomBar(selectedIndex: _selectedIndex),
    );
  }

  Widget _buildInventoryItem(String title, String subtitle, String imagePath, int foodID) {
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      elevation: 3,
      margin: EdgeInsets.symmetric(vertical: 8.0),
      child: ListTile(
        leading: serverIp != null && imagePath.isNotEmpty && !imagePath.endsWith('default.png')
            ? ClipRRect(
          borderRadius: BorderRadius.circular(8.0),
          child: Image.network(
            'http://$serverIp/waste_less_chef/$imagePath',
            width: 55, height: 55, fit: BoxFit.cover,
            errorBuilder: (c, e, s) => Icon(Icons.image_not_supported, size: 50, color: Colors.grey),
          ),
        )
            : Container( // Placeholder for default image
          width: 55, height: 55,
          decoration: BoxDecoration(
            color: Colors.grey[200],
            borderRadius: BorderRadius.circular(8.0),
          ),
          child: Icon(Icons.fastfood, size: 30, color: Colors.grey[500]),
        ),
        title: Text(title, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        subtitle: Text(subtitle, style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w500)),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: Icon(Icons.edit_note, color: Colors.blueGrey[700], size: 26),
              tooltip: 'Edit / View Details',
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => InventoryDetailScreen(foodID: foodID)),
                ).then((result) {
                  if (result == true) fetchFoodItems();
                });
              },
            ),
            IconButton(
              icon: Icon(Icons.delete_outline, color: Colors.red[700], size: 26),
              tooltip: 'Delete Item',
              onPressed: () {
                _showDeleteConfirmationDialog(foodID, title);
              },
            ),
          ],
        ),
        onTap: () { // Keep onTap for quick navigation to details
          Navigator.push(
            context,
            MaterialPageRoute(builder: (context) => InventoryDetailScreen(foodID: foodID)),
          ).then((result) {
            if (result == true) fetchFoodItems(); // Refresh if details screen indicated an update
          });
        },
      ),
    );
  }

  Widget _buildCategoryChip(String label) {
    bool isSelected = _selectedCategory == label;
    return GestureDetector(
      onTap: () => setState(() => _selectedCategory = label),
      child: AnimatedContainer(
        duration: Duration(milliseconds: 300),
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          gradient: isSelected
              ? LinearGradient(colors: [Color(0xFFD4A373), Color(0xFFEEC373)], begin: Alignment.topLeft, end: Alignment.bottomRight)
              : LinearGradient(colors: [Colors.grey[300]!, Colors.grey[400]!], begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(20),
          boxShadow: isSelected ? [BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(1, 1))] : [],
        ),
        child: Text(label, style: TextStyle(color: isSelected ? Colors.white : Colors.black87, fontWeight: FontWeight.bold)),
      ),
    );
  }
}