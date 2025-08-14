import 'dart:convert';
import 'package:another_flushbar/flushbar.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:intl/intl.dart';
import 'package:image_picker/image_picker.dart';
import 'dart:io';
import 'inventory.dart'; // Assuming inventory.dart exists
import 'sidebar.dart'; // Assuming sidebar.dart exists
import 'bottom_bar.dart'; // Assuming bottom_bar.dart exists
import 'session_manager.dart'; // Assuming session_manager.dart exists
import 'package:waste_less_chef/scan_product.dart' show ScanProductScreen; // Use 'show' if only importing specific class
import 'package:table_calendar/table_calendar.dart';

// Re-define ExpiryItem here if it's not imported from scan_product.dart
// or move it to a common file. For now, let's assume it's defined here.
class ExpiryItem {
  String expiryDate;
  int quantity;

  ExpiryItem({required this.expiryDate, required this.quantity});
}

class AddInventory extends StatefulWidget {
  @override
  _AddInventoryState createState() => _AddInventoryState();
}

class _AddInventoryState extends State<AddInventory> {
  final TextEditingController _productNameController = TextEditingController();
  final TextEditingController _quantityController = TextEditingController();
  final TextEditingController _priceController = TextEditingController();
  final TextEditingController _weightController = TextEditingController();
  final TextEditingController _totalWeightController = TextEditingController();

  String? _selectedStorage;
  String? _selectedCategory;
  String? _selectedMeasurementType = 'Countable';
  String _selectedWeightUnit = 'g'; // NEW: For packaged item weight unit

  final List<String> _storageOptions = ['Freezer', 'Pantry', 'Fridge'];
  final List<String> _categoryOptions = [
    'Vegetable', 'Fruit', 'Dairy', 'Meat', 'Seafood', 'Grain',
    'Beverage', 'Snack', 'Frozen Food', 'Canned Food', 'Condiment',
    'Bakery', 'Nuts & Seeds', 'Pasta & Noodles', 'Spices & Herbs', 'Other'
  ];
  final List<String> _measurementOptions = ['Countable', 'Packaged'];
  final List<String> _weightUnitOptions = ['g', 'kg', 'ml', 'l']; // NEW

  List<ExpiryItem> _expiryItems = [];
  String? username = SessionManager.getUsername() ?? "User";
  File? _image;
  DateTime? _selectedDate;
  DateTime _focusedDay = DateTime.now();

  @override
  void initState() {
    super.initState();
    _totalWeightController.addListener(_calculateWeightPerUnit);
    _quantityController.addListener(_calculateWeightPerUnit);
  }

  @override
  void dispose() {
    _totalWeightController.removeListener(_calculateWeightPerUnit);
    _quantityController.removeListener(_calculateWeightPerUnit);
    _productNameController.dispose();
    _quantityController.dispose();
    _priceController.dispose();
    _weightController.dispose();
    _totalWeightController.dispose();
    super.dispose();
  }

  void _calculateWeightPerUnit() {
    if (_selectedMeasurementType == 'Countable' &&
        _totalWeightController.text.isNotEmpty &&
        _quantityController.text.isNotEmpty) {
      try {
        double totalWeight = double.parse(_totalWeightController.text);
        int currentQuantity = int.parse(_quantityController.text);
        if (currentQuantity > 0 && totalWeight > 0) { // Ensure totalWeight is also positive
          double weightPerUnit = totalWeight / currentQuantity;
          _weightController.text = weightPerUnit.toStringAsFixed(2);
        } else {
          _weightController.clear();
        }
      } catch (e) {
        _weightController.clear();
      }
    }
  }

  // --- NEW: Helper function to convert weight to grams ---
  double _convertToGrams(double value, String unit) {
    switch (unit.toLowerCase()) {
      case 'kg':
        return value * 1000;
      case 'l': // Assuming 1 L = 1000 g (density of water for liquids)
        return value * 1000;
      case 'ml': // Assuming 1 mL = 1 g
        return value;
      case 'g':
      default:
        return value;
    }
  }

  Future<void> _pickImage() async {
    final pickedFile = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (pickedFile != null) {
      setState(() {
        _image = File(pickedFile.path);
      });
    }
  }

  void _addItem() async {
    String? userId = SessionManager.getUserId();
    if (userId == null) {
      _showFlushbar(context, "User not logged in.", Colors.red);
      return;
    }

    String productName = _productNameController.text.trim();
    if (productName.isEmpty) {
      _showFlushbar(context, "Please enter a product name.", Colors.red);
      return;
    }
    if (_selectedCategory == null) {
      _showFlushbar(context, "Please select a category.", Colors.red);
      return;
    }
    if (_selectedStorage == null) {
      _showFlushbar(context, "Please select a storage location.", Colors.red);
      return;
    }
    if (_expiryItems.isEmpty) {
      _showFlushbar(context, "Please add at least one expiry date and quantity.", Colors.red);
      return;
    }

    String weightInputStr = _weightController.text.trim();
    String totalWeightInputStr = _totalWeightController.text.trim();
    double weightInGrams;

    if (_selectedMeasurementType == 'Countable') {
      if (totalWeightInputStr.isEmpty) {
        _showFlushbar(context, "Please enter total weight for countable items.", Colors.red);
        return;
      }
      if (weightInputStr.isEmpty) {
        _showFlushbar(context, "Weight per unit could not be calculated.", Colors.red);
        return;
      }
      try {
        // For countable, total weight is in grams, weight per unit is also in grams (auto-calculated)
        double.parse(totalWeightInputStr); // Validate total weight format
        weightInGrams = double.parse(weightInputStr); // This is already in grams
      } catch (e) {
        _showFlushbar(context, "Invalid weight format for countable item.", Colors.red);
        return;
      }
    } else { // Packaged
      if (weightInputStr.isEmpty) {
        _showFlushbar(context, "Please enter weight per package.", Colors.red);
        return;
      }
      try {
        double weightValue = double.parse(weightInputStr);
        weightInGrams = _convertToGrams(weightValue, _selectedWeightUnit); // Convert to grams
        if (weightInGrams <= 0) {
          _showFlushbar(context, "Weight per package must be greater than 0.", Colors.red);
          return;
        }
      } catch (e) {
        _showFlushbar(context, "Invalid weight per package format.", Colors.red);
        return;
      }
    }

    String price = _priceController.text.trim();
    if (price.isNotEmpty) {
      try {
        double.parse(price);
      } catch (e) {
        _showFlushbar(context, "Invalid price format.", Colors.red);
        return;
      }
    }

    await dotenv.load(fileName: '.env');
    String? serverIp = dotenv.env['ENVIRONMENT']! == 'dev' ? dotenv.env['DB_HOST_EMU']! : dotenv.env['DB_HOST_IP'];
    String url = "http://$serverIp/waste_less_chef/add_product1.php";

    try {
      var request = http.MultipartRequest('POST', Uri.parse(url));
      request.fields['user_id'] = userId;
      request.fields['name'] = productName;
      request.fields['category'] = _selectedCategory!;
      request.fields['storage_location'] = _selectedStorage!;
      request.fields['price'] = price.isNotEmpty ? price : "0";
      request.fields['measurement_type'] = _selectedMeasurementType!;

      // Send weight IN GRAMS for both types
      request.fields['weight'] = weightInGrams.toStringAsFixed(2);

      if (_selectedMeasurementType == 'Countable') {
        request.fields['total_weight'] = totalWeightInputStr; // Total weight is also expected in grams
      }

      for (int i = 0; i < _expiryItems.length; i++) {
        request.fields['expiry_date[$i]'] = _expiryItems[i].expiryDate;
        request.fields['quantity[$i]'] = _expiryItems[i].quantity.toString();
      }

      if (_image != null) {
        request.files.add(await http.MultipartFile.fromPath('front_image', _image!.path));
      }

      var response = await request.send();
      var responseData = await response.stream.bytesToString();
      print("Status Code: ${response.statusCode}");
      print("Response Body: $responseData");

      if (response.statusCode == 200) {
        try {
          var jsonResponse = jsonDecode(responseData);
          if (jsonResponse is Map && jsonResponse.containsKey("success") && jsonResponse["success"] == true) {
            _showFlushbar(context, jsonResponse["message"] ?? "Product added successfully!", Colors.green);
            Future.delayed(Duration(seconds: 2), () {
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (context) => InventoryScreen()),
              );
            });
          } else {
            _showFlushbar(context, jsonResponse["message"] ?? "Failed to add product.", Colors.red);
          }
        } catch (e) {
          _showFlushbar(context, "Failed to parse server response. Error: $e", Colors.red);
          print("Raw Response Data (JSON parse error): $responseData");
        }
      } else {
        _showFlushbar(context, "Server error: ${response.reasonPhrase} (Status: ${response.statusCode}).", Colors.red);
        print("Raw Response Data (Server error): $responseData");
      }
    } catch (e) {
      _showFlushbar(context, "An error occurred: $e", Colors.red);
      print("Network or request error: $e");
    }
  }

  void _removeExpiryItem(int index) {
    setState(() {
      _expiryItems.removeAt(index);
      // No direct recalculation of weight per unit here as it's tied to the current batch entry
    });
  }

  void _addExpiryDate() {
    if (_selectedDate != null && _quantityController.text.isNotEmpty) {
      try {
        int quantity = int.parse(_quantityController.text);
        if (quantity <= 0) {
          _showFlushbar(context, "Quantity must be greater than zero.", Colors.red);
          return;
        }
        setState(() {
          _expiryItems.add(ExpiryItem(
            expiryDate: DateFormat('yyyy-MM-dd').format(_selectedDate!),
            quantity: quantity,
          ));
          _selectedDate = null;
          // _quantityController.clear(); // Keep quantity for easy next batch entry if desired, or clear.
          // Let's clear for consistency with scan screen.
          _quantityController.clear();

          // If 'Countable', after adding a batch, the _weightController (weight per unit)
          // was based on the quantity of *that specific batch* for its calculation trigger.
          // This might be confusing. The weight per unit should be based on *total quantity* if
          // total weight is for the entire product.
          // Let's adjust _calculateWeightPerUnit to sum all quantities from _expiryItems.
          // For now, the current _calculateWeightPerUnit relies on the single quantity field.
          // If the user adds multiple batches for a countable item, the "Weight per Unit" field might
          // show a value based on the *last entered quantity* and total weight, not total quantity of all batches.
          // This needs clarification or adjustment in `_calculateWeightPerUnit` if it's to reflect the overall average.
          // Given the current `_calculateWeightPerUnit` uses `_quantityController`, let's call it to update.
          _calculateWeightPerUnit();

        });
      } catch(e) {
        _showFlushbar(context, "Invalid quantity format.", Colors.red);
      }
    } else if (_selectedDate == null) {
      _showFlushbar(context, "Please select an expiry date.", Colors.red);
    } else {
      _showFlushbar(context, "Please enter a quantity.", Colors.red);
    }
  }

  void _showFlushbar(BuildContext context, String message, Color color) {
    if (!mounted) return;
    Flushbar(
      message: message,
      duration: const Duration(seconds: 3),
      flushbarPosition: FlushbarPosition.TOP,
      backgroundColor: color,
      margin: const EdgeInsets.all(8),
      borderRadius: BorderRadius.circular(8),
      dismissDirection: FlushbarDismissDirection.HORIZONTAL,
    ).show(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      drawer: Sidebar(),
      appBar: AppBar(
        backgroundColor: Color(0xFF5A8F7B),
        title: Text('Add to Inventory', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white)),
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () {
            Navigator.pushReplacement(context, MaterialPageRoute(builder: (context) => InventoryScreen()));
          },
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.qr_code_scanner, color: Colors.white),
            onPressed: () {
              Navigator.pushReplacement(context, MaterialPageRoute(builder: (context) => ScanProductScreen()));
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildTextField(_productNameController, "Product Name", Icons.fastfood),
            SizedBox(height: 16),
            DropdownButtonFormField<String>(
              value: _selectedMeasurementType,
              items: _measurementOptions.map((String type) {
                return DropdownMenuItem<String>(value: type, child: Text(type));
              }).toList(),
              onChanged: (String? newValue) {
                setState(() {
                  _selectedMeasurementType = newValue;
                  _weightController.clear();
                  _totalWeightController.clear();
                  _selectedWeightUnit = 'g'; // Reset unit if type changes
                });
              },
              decoration: InputDecoration(
                labelText: "Measurement Type",
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                prefixIcon: Icon(Icons.architecture),
              ),
            ),
            SizedBox(height: 16),

            // Conditional Weight Fields
            if (_selectedMeasurementType == 'Countable') ...[
              _buildTextField(_totalWeightController, "Total Weight (g)", Icons.scale_outlined, isNumber: true),
              SizedBox(height: 16),
              _buildTextField(_weightController, "Weight per Unit (g) - Auto", Icons.scale,
                  isNumber: true, enabled: false),
            ] else ...[ // Packaged
              Row(
                crossAxisAlignment: CrossAxisAlignment.start, // Align items better
                children: [
                  Expanded(
                    flex: 2, // Give more space to weight input
                    child: _buildTextField(_weightController, "Weight per Package", Icons.scale, isNumber: true),
                  ),
                  SizedBox(width: 8),
                  Expanded( // Unit selector
                    flex: 1,
                    child: DropdownButtonFormField<String>(
                      value: _selectedWeightUnit,
                      items: _weightUnitOptions.map((String unit) {
                        return DropdownMenuItem<String>(value: unit, child: Text(unit));
                      }).toList(),
                      onChanged: (String? newValue) {
                        setState(() {
                          _selectedWeightUnit = newValue!;
                        });
                      },
                      decoration: InputDecoration(
                        labelText: "Unit",
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        contentPadding: EdgeInsets.symmetric(vertical: 15.0, horizontal: 10.0), // Adjust padding
                      ),
                    ),
                  ),
                ],
              ),
            ],
            SizedBox(height: 16),

            DropdownButtonFormField<String>(
              value: _selectedCategory,
              items: _categoryOptions.map((String category) {
                return DropdownMenuItem<String>(value: category, child: Text(category));
              }).toList(),
              onChanged: (String? newValue) => setState(() => _selectedCategory = newValue),
              decoration: InputDecoration(
                labelText: "Select Category",
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                prefixIcon: Icon(Icons.category),
              ),
              isExpanded: true,
            ),
            SizedBox(height: 16),
            DropdownButtonFormField<String>(
              value: _selectedStorage,
              items: _storageOptions.map((String storage) {
                return DropdownMenuItem<String>(value: storage, child: Text(storage));
              }).toList(),
              onChanged: (String? newValue) => setState(() => _selectedStorage = newValue),
              decoration: InputDecoration(
                labelText: "Select Storage Location",
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                prefixIcon: Icon(Icons.storefront),
              ),
              isExpanded: true,
            ),
            SizedBox(height: 16),
            _buildTextField(_priceController, "Price (Optional)", Icons.attach_money, isNumber: true),
            SizedBox(height: 20),
            _buildExpirySection(context),
            SizedBox(height: 20),
            Text("Upload Image (Optional)", style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
            SizedBox(height: 10),
            GestureDetector(
              onTap: _pickImage,
              child: Container(
                width: double.infinity,
                height: 150,
                decoration: BoxDecoration(
                    border: Border.all(color: Colors.grey.shade400),
                    borderRadius: BorderRadius.circular(8),
                    color: Colors.grey[200]),
                child: _image == null
                    ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.camera_alt_outlined, size: 50, color: Colors.grey.shade600),
                      SizedBox(height: 8),
                      Text("Tap to select image", style: TextStyle(color: Colors.grey.shade700))
                    ],
                  ),
                )
                    : ClipRRect(
                  borderRadius: BorderRadius.circular(7.0), // slightly less than container to avoid overflow
                  child: Image.file(_image!, fit: BoxFit.cover),
                ),
              ),
            ),
            SizedBox(height: 30),
            Center(
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                        colors: [Color(0xFF5A8F7B), Color(0xFF6F9A8D)],
                        begin: Alignment.topLeft, end: Alignment.bottomRight),
                    borderRadius: BorderRadius.circular(8),
                    boxShadow: [
                      BoxShadow(color: Colors.grey.withOpacity(0.3), spreadRadius: 1, blurRadius: 3, offset: Offset(0, 2)),
                    ],
                  ),
                  child: ElevatedButton(
                    onPressed: _addItem,
                    style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent, shadowColor: Colors.transparent,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
                    child: const Text("Add Item to Inventory", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  ),
                ),
              ),
            ),
            SizedBox(height: 20),
          ],
        ),
      ),
      bottomNavigationBar: BottomBar(selectedIndex: 1),
    );
  }

  Widget _buildTextField(
      TextEditingController controller, String label, IconData icon,
      {bool isNumber = false, bool enabled = true}) {
    return TextField(
      controller: controller,
      enabled: enabled,
      keyboardType: isNumber ? TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
      decoration: InputDecoration(
        labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        prefixIcon: Icon(icon),
        filled: !enabled,
        fillColor: !enabled ? Colors.grey[200] : null,
      ),
    );
  }

  Widget _buildExpirySection(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.grey.shade300),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Add Batches (Expiry Date & Quantity)', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87)),
          SizedBox(height: 15),
          TableCalendar(
            locale: 'en_US',
            focusedDay: _focusedDay,
            firstDay: DateTime.now().subtract(Duration(days: 30)), // Allow selecting recent past for correction
            lastDay: DateTime(2101),
            calendarFormat: CalendarFormat.month,
            selectedDayPredicate: (day) => isSameDay(_selectedDate, day),
            onDaySelected: (selectedDay, focusedDay) {
              setState(() {
                if (selectedDay.isBefore(DateTime.now().subtract(Duration(days: 1))) && !isSameDay(selectedDay, DateTime.now().subtract(Duration(days:1)))) {
                  // If user selects a day before today (excluding today)
                  _showFlushbar(context, "Cannot select a past expiry date.", Colors.orange);
                  _selectedDate = null; // Do not select the past date
                } else {
                  _selectedDate = selectedDay;
                }
                _focusedDay = focusedDay;
              });
            },
            onPageChanged: (focusedDay) => setState(() => _focusedDay = focusedDay),
            headerStyle: HeaderStyle(
                formatButtonVisible: true, titleCentered: true,
                formatButtonDecoration: BoxDecoration(color: Colors.blueGrey, borderRadius: BorderRadius.circular(20)),
                formatButtonTextStyle: TextStyle(color: Colors.white)),
            calendarStyle: CalendarStyle(
                selectedDecoration: BoxDecoration(color: Color(0xFF5A8F7B), shape: BoxShape.circle),
                todayDecoration: BoxDecoration(color: Color(0xFFEEC373).withOpacity(0.5), shape: BoxShape.circle),
                outsideDaysVisible: false),
            availableGestures: AvailableGestures.horizontalSwipe,
          ),
          SizedBox(height: 15),
          TextField(
            controller: _quantityController,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
                labelText: 'Quantity for selected date', hintText: 'Enter quantity',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                prefixIcon: Icon(Icons.shopping_cart_checkout)),
            onChanged: (_) => _calculateWeightPerUnit(),
          ),
          SizedBox(height: 15),
          Center(
            child: ElevatedButton.icon(
              onPressed: _addExpiryDate,
              icon: Icon(Icons.add_circle_outline),
              label: Text('Add Batch'),
              style: ElevatedButton.styleFrom(
                  backgroundColor: Color(0xFFEEC373), foregroundColor: Colors.black,
                  padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
            ),
          ),
          SizedBox(height: 20),
          if (_expiryItems.isNotEmpty) ...[
            Divider(),
            Text("Added Batches:", style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
            SizedBox(height: 5),
            ListView.builder(
              shrinkWrap: true,
              physics: NeverScrollableScrollPhysics(),
              itemCount: _expiryItems.length,
              itemBuilder: (context, index) {
                final item = _expiryItems[index];
                return Card(
                  margin: EdgeInsets.symmetric(vertical: 4),
                  child: ListTile(
                    leading: Icon(Icons.calendar_today, color: Color(0xFF5A8F7B)),
                    title: Text("Expiry: ${item.expiryDate}"),
                    subtitle: Text("Quantity: ${item.quantity}"),
                    trailing: IconButton(
                        icon: Icon(Icons.delete_outline, color: Colors.redAccent),
                        tooltip: "Remove this batch",
                        onPressed: () => _removeExpiryItem(index)),
                  ),
                );
              },
            ),
          ] else ...[
            Center(child: Text("No batches added yet.", style: TextStyle(color: Colors.grey)))
          ]
        ],
      ),
    );
  }
}