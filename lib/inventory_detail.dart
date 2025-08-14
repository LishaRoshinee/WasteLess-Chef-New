import 'dart:convert';
import 'dart:io'; // For File
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart'; // For ImagePicker
import 'package:waste_less_chef/bottom_bar.dart';
import 'package:waste_less_chef/sidebar.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:intl/intl.dart';

class InventoryDetailScreen extends StatefulWidget {
  final int foodID;

  InventoryDetailScreen({required this.foodID});

  @override
  _InventoryDetailScreenState createState() => _InventoryDetailScreenState();
}

class _InventoryDetailScreenState extends State<InventoryDetailScreen> {
  Map<String, dynamic>? productDetails;
  List<dynamic> expiryDates = [];
  String? serverIp;
  CalendarFormat _calendarFormat = CalendarFormat.month;
  DateTime _focusedDay = DateTime.now();
  DateTime? _selectedDay;
  final _formKey = GlobalKey<FormState>();

  TextEditingController _nameController = TextEditingController();
  TextEditingController _priceController = TextEditingController();
  TextEditingController _newBatchQuantityController = TextEditingController(); // For ADDING new expiry
  String? _selectedCategory;
  String? _newBatchSelectedStorageLocation; // For ADDING new expiry

  File? _imageFile;

  bool _isLoading = true;


  @override
  void initState() {
    super.initState();
    loadServerIp();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _priceController.dispose();
    _newBatchQuantityController.dispose();
    super.dispose();
  }

  Future<void> loadServerIp() async {
    setState(() => _isLoading = true);
    await dotenv.load(fileName: ".env");
    serverIp = dotenv.env['ENVIRONMENT']! == 'dev'
        ? dotenv.env['DB_HOST_EMU']
        : dotenv.env['DB_HOST_IP'];
    if (serverIp != null) {
      await fetchProductDetails();
    } else {
      print("Error: Server IP not loaded from .env");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: Server configuration missing.')),
        );
      }
    }
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> fetchProductDetails() async {
    if (serverIp == null) return;
    if (!mounted) return;
    setState(() => _isLoading = true);

    final url = Uri.parse('http://$serverIp/waste_less_chef/get_product_details.php?foodID=${widget.foodID}');
    try {
      final response = await http.get(url);
      if (mounted) {
        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          if (data is Map && data.containsKey("status") && data["status"] == "success") {
            productDetails = data["product"];
            expiryDates = data["expiry_dates"] ?? [];
            _nameController.text = productDetails!['Name'] ?? '';
            _priceController.text = productDetails!['Price']?.toString() ?? '';
            _selectedCategory = productDetails!['Category'];
            _imageFile = null;

            if (expiryDates.isNotEmpty) {
              expiryDates.sort((a, b) => DateTime.parse(a['Expiry_Date'])
                  .compareTo(DateTime.parse(b['Expiry_Date'])));
            }
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Error fetching details: ${data['message'] ?? 'Unknown error'}')),
            );
          }
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Server error: ${response.statusCode}')),
          );
        }
      }
    } catch (e) {
      print("Error fetching product details: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Network error: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _pickImage() async {
    final ImagePicker picker = ImagePicker();
    final XFile? pickedFile = await picker.pickImage(source: ImageSource.gallery, imageQuality: 70);
    if (pickedFile != null && mounted) {
      setState(() {
        _imageFile = File(pickedFile.path);
      });
    }
  }

  Future<void> _updateProductDetails() async {
    if (serverIp == null || !mounted) return;
    if (!_formKey.currentState!.validate()) return;

    final updateUrl = Uri.parse('http://$serverIp/waste_less_chef/expiry_operations.php');
    var request = http.MultipartRequest('POST', updateUrl);

    request.fields['action'] = 'update_product';
    request.fields['foodID'] = widget.foodID.toString();
    request.fields['name'] = _nameController.text;
    request.fields['price'] = _priceController.text.isNotEmpty ? _priceController.text : "0.00";
    request.fields['category'] = _selectedCategory!;
    // Note: MeasurementType and average_weight_g are part of food_items, not typically changed here
    // If they need to be editable, that's a separate feature for the product itself.

    if (_imageFile != null) {
      request.files.add(await http.MultipartFile.fromPath('image', _imageFile!.path));
    }

    try {
      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);

      if (mounted) {
        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          if (data['status'] == 'success') {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Product updated successfully'), backgroundColor: Colors.green),
            );
            fetchProductDetails();
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Error updating product: ${data['message']}')),
            );
          }
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Server error updating product: ${response.statusCode}')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error updating product: $e')),
        );
      }
    }
  }

  Future<void> _updateExpiryDetails(Map<String, dynamic> expiry) async {
    if (serverIp == null || !mounted) return;

    final String newQuantity = expiry['Quantity_Editor']?.toString() ?? expiry['Quantity'].toString();
    final String newPlaceStore = expiry['Place_Store_Editor'] ?? expiry['Place_Store'];

    if (int.tryParse(newQuantity) == null || int.parse(newQuantity) <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Please enter a valid positive quantity for the batch.')),
      );
      return;
    }

    try {
      final updateUrl = Uri.parse('http://$serverIp/waste_less_chef/expiry_operations.php');
      final response = await http.post(updateUrl, body: {
        'action': 'update_expiry',
        'expiryID': expiry['ExpiryID'].toString(),
        'quantity': newQuantity,
        'storageLocation': newPlaceStore,
      });

      if (mounted) {
        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          if (data['status'] == 'success') {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Batch details updated successfully'), backgroundColor: Colors.green),
            );
            fetchProductDetails();
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Error updating batch: ${data['message']}')),
            );
          }
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Server error updating batch: ${response.statusCode}')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error updating batch details: $e')),
        );
      }
    }
  }

  Future<void> _addNewExpiryDate() async {
    if (serverIp == null || !mounted) return;
    if (_selectedDay == null || _newBatchQuantityController.text.isEmpty || _newBatchSelectedStorageLocation == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Please select a date, enter quantity, and choose storage location for the new batch.')),
      );
      return;
    }
    if (int.tryParse(_newBatchQuantityController.text) == null || int.parse(_newBatchQuantityController.text) <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Please enter a valid positive quantity for the new batch.')),
      );
      return;
    }

    // MeasurementType and average_weight_g are properties of productDetails (food_item)
    // No need to send them again for adding a new batch to an existing item.
    // The backend can infer or use existing food_item properties if needed.

    try {
      final addUrl = Uri.parse('http://$serverIp/waste_less_chef/expiry_operations.php');
      final response = await http.post(addUrl, body: {
        'action': 'add_expiry',
        'foodID': widget.foodID.toString(),
        'expiryDate': DateFormat('yyyy-MM-dd').format(_selectedDay!),
        'quantity': _newBatchQuantityController.text,
        'storageLocation': _newBatchSelectedStorageLocation!,
        // The backend will generate Batch_Number
      });

      if (mounted) {
        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          if (data['status'] == 'success') {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('New batch added successfully'), backgroundColor: Colors.green),
            );
            _newBatchQuantityController.clear();
            _newBatchSelectedStorageLocation = null;
            // _selectedDay = null; // Optional: clear selected day after adding
            fetchProductDetails();
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Error adding batch: ${data['message']}')),
            );
          }
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Server error adding batch: ${response.statusCode}')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error adding batch: $e')),
        );
      }
    }
  }

  DateTime? _tryParseDate(String? dateString) {
    if (dateString == null) return null;
    try {
      return DateTime.parse(dateString);
    } catch (e) {
      print("Error parsing date: $dateString - $e");
      return null;
    }
  }

  Set<DateTime> getExpiryDatesForCalendar() {
    return expiryDates
        .map((e) => _tryParseDate(e['Expiry_Date']))
        .where((date) => date != null)
        .map((date) => DateTime.utc(date!.year, date.month, date.day))
        .toSet();
  }

  List<dynamic> getEventsForDay(DateTime day) {
    final normalizedDay = DateTime.utc(day.year, day.month, day.day);
    return expiryDates.where((expiry) {
      final expiryDate = _tryParseDate(expiry['Expiry_Date']);
      if (expiryDate == null) return false;
      final normalizedExpiryDate = DateTime.utc(expiryDate.year, expiryDate.month, expiryDate.day);
      return normalizedExpiryDate.isAtSameMomentAs(normalizedDay);
    }).toList();
  }

  Widget _buildOverallExpiryInfo() {
    if (expiryDates.isEmpty) {
      return Card(
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Center(child: Text("No batch information available.", style: TextStyle(fontSize: 16, color: Colors.grey[700]))),
        ),
      );
    }

    DateTime? earliestExpiryDate;
    int totalQuantity = 0;

    for (var expiry in expiryDates) {
      final date = _tryParseDate(expiry['Expiry_Date']);
      if (date != null) {
        if (earliestExpiryDate == null || date.isBefore(earliestExpiryDate)) {
          earliestExpiryDate = date;
        }
      }
      totalQuantity += (int.tryParse(expiry['Quantity']?.toString() ?? '0') ?? 0);
    }
    bool isSoonToExpire = earliestExpiryDate != null && earliestExpiryDate.isBefore(DateTime.now().add(Duration(days: 3)));
    String measurementType = productDetails?['MeasurementType'] ?? 'Units';
    String unitLabel = measurementType == 'Packaged' ? 'Packages' : 'Units';


    return Card(
      elevation: 4,
      margin: EdgeInsets.symmetric(vertical: 8.0),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                Column(
                  children: [
                    Text("Next Expiry", style: TextStyle(color: Colors.grey[600], fontSize: 14)),
                    SizedBox(height: 4),
                    Text(
                      earliestExpiryDate != null ? DateFormat('dd MMM yyyy').format(earliestExpiryDate) : "N/A",
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: isSoonToExpire ? Colors.redAccent : Color(0xFF5A8F7B)),
                    ),
                  ],
                ),
                Container(height: 40, width: 1, color: Colors.grey[300]),
                Column(
                  children: [
                    Text("Total Quantity", style: TextStyle(color: Colors.grey[600], fontSize: 14)),
                    SizedBox(height: 4),
                    Text(
                      "$totalQuantity $unitLabel",
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Color(0xFF5A8F7B)),
                    ),
                  ],
                ),
              ],
            ),
            if (productDetails?['average_weight_g'] != null && totalQuantity > 0) ...[
              Divider(height: 20, thickness: 0.5),
              Text(
                "Approx. Total Weight: ${(totalQuantity * (double.tryParse(productDetails!['average_weight_g'].toString()) ?? 0.0) / 1000).toStringAsFixed(2)} kg",
                style: TextStyle(fontSize: 14, color: Colors.blueGrey, fontStyle: FontStyle.italic),
              ),
              Text(
                "(Based on avg. ${productDetails!['average_weight_g']}g per $unitLabel)",
                style: TextStyle(fontSize: 12, color: Colors.grey[500], fontStyle: FontStyle.italic),
              ),
            ]
          ],
        ),
      ),
    );
  }


  @override
  Widget build(BuildContext context) {
    bool hasEventsForSelectedDay = _selectedDay != null && getEventsForDay(_selectedDay!).isNotEmpty;
    bool canAddNewForSelectedDay = _selectedDay != null; // Always allow adding new if a day is selected

    return Scaffold(
      backgroundColor: Colors.white,
      drawer: Sidebar(),
      appBar: AppBar(
        backgroundColor: Color(0xFF5A8F7B),
        title: Text('Product Details', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white)),
        iconTheme: IconThemeData(color: Colors.white),
        leading: IconButton(icon: Icon(Icons.arrow_back, color: Colors.white), onPressed: () => Navigator.pop(context)),
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: Color(0xFF5A8F7B)))
          : productDetails == null // Check if product details failed to load
          ? Center(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Text(
            "Failed to load product details. Please try again.",
            style: TextStyle(fontSize: 16, color: Colors.redAccent),
            textAlign: TextAlign.center,
          ),
        ),
      )
          : SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 80.0),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildOverallExpiryInfo(),
              SizedBox(height: 20),

              Text("Product Information", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87)),
              SizedBox(height: 8),
              Card(
                elevation: 4,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Stack(
                        alignment: Alignment.bottomRight,
                        children: [
                          Container(
                            height: 150, width: 150,
                            decoration: BoxDecoration(
                                color: Colors.grey[200],
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.grey.shade300)),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(11),
                              child: _imageFile != null
                                  ? Image.file(_imageFile!, fit: BoxFit.cover)
                                  : (productDetails!['Image'] != null && serverIp != null
                                  ? Image.network('http://$serverIp/waste_less_chef/${productDetails!['Image']}',
                                  fit: BoxFit.cover,
                                  errorBuilder: (c, e, s) => Icon(Icons.broken_image, size: 80, color: Colors.grey))
                                  : Icon(Icons.image_not_supported, size: 80, color: Colors.grey)),
                            ),
                          ),
                          Positioned(bottom: 4, right: 4,
                            child: Material(
                              color: Color(0xFF5A8F7B), borderRadius: BorderRadius.circular(20), elevation: 2,
                              child: InkWell(
                                onTap: _pickImage, borderRadius: BorderRadius.circular(20),
                                child: Padding(padding: const EdgeInsets.all(6.0),
                                    child: Icon(Icons.edit, color: Colors.white, size: 18)),
                              ),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 16),
                      buildProductDetailTextField('Product Name', _nameController),
                      buildProductDetailTextField('Price', _priceController, isCurrency: true),
                      buildCategoryDropdown(),
                      Padding( // Display MeasurementType and Average Weight (read-only)
                        padding: const EdgeInsets.symmetric(vertical: 8.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text("Measurement: ${productDetails!['MeasurementType'] ?? 'N/A'}", style: TextStyle(fontSize: 15, color: Colors.black54)),
                            if (productDetails!['average_weight_g'] != null)
                              Text("Avg. Weight per Unit/Package: ${productDetails!['average_weight_g']}g", style: TextStyle(fontSize: 15, color: Colors.black54)),
                          ],
                        ),
                      ),
                      SizedBox(height: 20),
                      ElevatedButton.icon(
                        icon: Icon(Icons.save_alt_outlined, color: Colors.white),
                        label: Text('Update Info', style: TextStyle(fontSize: 16, color: Colors.white)),
                        onPressed: _updateProductDetails,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Color(0xFFD4A373),
                          padding: EdgeInsets.symmetric(horizontal: 30, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          elevation: 3,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: 24),

              Text("Batch Management", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87)),
              SizedBox(height: 8),
              Card(
                elevation: 4,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TableCalendar(
                        firstDay: DateTime.utc(DateTime.now().year - 2),
                        lastDay: DateTime.utc(DateTime.now().year + 5),
                        focusedDay: _focusedDay,
                        calendarFormat: _calendarFormat,
                        selectedDayPredicate: (day) => isSameDay(_selectedDay, day),
                        onDaySelected: (selectedDay, focusedDay) {
                          if (!isSameDay(_selectedDay, selectedDay)) {
                            setState(() {
                              if (selectedDay.isBefore(DateTime.now().subtract(Duration(days: 1))) && !isSameDay(selectedDay, DateTime.now().subtract(Duration(days:1)))) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text("Cannot select a past expiry date."), backgroundColor: Colors.orange),
                                );
                                _selectedDay = null; // Do not select the past date
                              } else {
                                _selectedDay = selectedDay;
                              }
                              _focusedDay = focusedDay;
                              _newBatchQuantityController.clear();
                              _newBatchSelectedStorageLocation = null;
                            });
                          }
                        },
                        onFormatChanged: (format) {
                          if (_calendarFormat != format) setState(() => _calendarFormat = format);
                        },
                        onPageChanged: (focusedDay) => _focusedDay = focusedDay,
                        eventLoader: getEventsForDay,
                        calendarBuilders: CalendarBuilders(
                          markerBuilder: (context, date, events) {
                            if (events.isNotEmpty) {
                              return Positioned(right: 1, bottom: 1,
                                  child: Container(width: 7, height: 7,
                                      decoration: BoxDecoration(color: Colors.redAccent, shape: BoxShape.circle)));
                            } return null;
                          },
                        ),
                        calendarStyle: CalendarStyle(
                          todayDecoration: BoxDecoration(color: Colors.amber.shade300, shape: BoxShape.circle),
                          selectedDecoration: BoxDecoration(color: Color(0xFF5A8F7B), shape: BoxShape.circle),
                          outsideDaysVisible: false,
                        ),
                        headerStyle: HeaderStyle(
                          formatButtonVisible: true, titleCentered: true,
                          formatButtonTextStyle: TextStyle(color: Colors.white),
                          formatButtonDecoration: BoxDecoration(
                              color: Color(0xFF5A8F7B).withOpacity(0.7),
                              borderRadius: BorderRadius.circular(12.0)),
                        ),
                      ),
                      SizedBox(height: 16),

                      if (hasEventsForSelectedDay)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Existing Batches for ${DateFormat('dd MMM yyyy').format(_selectedDay!)}:',
                                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.deepOrange)),
                            SizedBox(height: 8),
                            ...getEventsForDay(_selectedDay!).map((expiry) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8.0),
                              child: Container(
                                padding: EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                    border: Border.all(color: Colors.grey.shade300),
                                    borderRadius: BorderRadius.circular(8)),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text("Batch Number: ${expiry['Batch_Number'] ?? 'N/A'}", style: TextStyle(fontWeight: FontWeight.w500, color: Colors.black54)),
                                    SizedBox(height: 8),
                                    buildEditableStorageLocationDropdown(expiry),
                                    SizedBox(height: 8),
                                    buildEditableQuantityField(expiry),
                                    SizedBox(height: 12),
                                    Center(
                                      child: ElevatedButton(
                                        onPressed: () => _updateExpiryDetails(expiry),
                                        child: Text('Update Batch', style: TextStyle(color: Colors.white)),
                                        style: ElevatedButton.styleFrom(backgroundColor: Colors.orangeAccent),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )).toList(),
                            Divider(height: 20),
                          ],
                        ),

                      // Always show "Add New Batch" section if a day is selected
                      if (canAddNewForSelectedDay)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Add New Batch for ${DateFormat('dd MMM yyyy').format(_selectedDay!)}:',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF5A8F7B))),
                            SizedBox(height: 8),
                            buildNewBatchStorageLocationDropdown(),
                            SizedBox(height: 8),
                            buildProductDetailTextField('Quantity for New Batch', _newBatchQuantityController, isNumber: true),
                            SizedBox(height: 12),
                            Center(
                              child: ElevatedButton(
                                onPressed: _addNewExpiryDate,
                                child: Text('Add New Batch', style: TextStyle(color: Colors.white)),
                                style: ElevatedButton.styleFrom(backgroundColor: Color(0xFF5A8F7B)),
                              ),
                            ),
                          ],
                        ),

                      if (_selectedDay == null)
                        Padding(
                          padding: const EdgeInsets.only(top: 16.0),
                          child: Center(
                            child: Text('Select a date to view or add batch details.',
                                style: TextStyle(color: Colors.grey[600], fontStyle: FontStyle.italic),
                                textAlign: TextAlign.center),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: BottomBar(),
    );
  }

  Widget buildCategoryDropdown() {
    final categories = [
      'Vegetable', 'Fruit', 'Dairy', 'Meat', 'Seafood', 'Grain', 'Beverage', 'Snack',
      'Frozen Food', 'Canned Food', 'Condiment', 'Bakery', 'Nuts & Seeds',
      'Pasta & Noodles', 'Spices & Herbs', 'Other'
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: DropdownButtonFormField<String>(
        value: _selectedCategory,
        items: categories.map((cat) => DropdownMenuItem(value: cat, child: Text(cat))).toList(),
        onChanged: (val) => setState(() => _selectedCategory = val),
        decoration: InputDecoration(labelText: 'Category', border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            filled: true, fillColor: Colors.white, contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12)),
        validator: (v) => v == null || v.isEmpty ? 'Select category' : null,
        isExpanded: true,
      ),
    );
  }

  // For adding new batch storage location
  Widget buildNewBatchStorageLocationDropdown() {
    final locations = ['Freezer', 'Pantry', 'Fridge'];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: DropdownButtonFormField<String>(
        value: _newBatchSelectedStorageLocation,
        hint: Text('Select Location for New Batch'),
        items: locations.map((loc) => DropdownMenuItem(value: loc, child: Text(loc))).toList(),
        onChanged: (val) => setState(() => _newBatchSelectedStorageLocation = val),
        decoration: InputDecoration(labelText: 'Storage Location (New Batch)', border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            filled: true, fillColor: Colors.white, contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12)),
        validator: (v) => v == null || v.isEmpty ? 'Select storage location' : null,
        isExpanded: true,
      ),
    );
  }

  Widget buildEditableStorageLocationDropdown(Map<String, dynamic> expiry) {
    final locations = ['Freezer', 'Pantry', 'Fridge'];
    String? currentValue = expiry['Place_Store_Editor'] ?? expiry['Place_Store'];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: DropdownButtonFormField<String>(
        key: ValueKey('storage_${expiry['ExpiryID']}'), value: currentValue,
        hint: Text('Select Location'),
        items: locations.map((loc) => DropdownMenuItem(value: loc, child: Text(loc))).toList(),
        onChanged: (val) => setState(() => expiry['Place_Store_Editor'] = val),
        decoration: InputDecoration(labelText: 'Storage Location', border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            filled: true, fillColor: Colors.white, contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12)),
        validator: (v) => v == null || v.isEmpty ? 'Select storage location' : null,
        isExpanded: true,
      ),
    );
  }

  Widget buildEditableQuantityField(Map<String, dynamic> expiry) {
    String initialVal = expiry['Quantity_Editor']?.toString() ?? expiry['Quantity']?.toString() ?? '0';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: TextFormField(
        key: ValueKey('quantity_${expiry['ExpiryID']}'), initialValue: initialVal,
        decoration: InputDecoration(labelText: 'Quantity', border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            filled: true, fillColor: Colors.white, contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12)),
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        onChanged: (val) => setState(() => expiry['Quantity_Editor'] = val),
        validator: (v) {
          if (v == null || v.isEmpty) return 'Enter quantity';
          final n = int.tryParse(v);
          if (n == null) return 'Valid number required';
          if (n <= 0) return 'Quantity must be > 0';
          return null;
        },
      ),
    );
  }

  Widget buildProductDetailTextField(String label, TextEditingController controller, {bool isCurrency = false, bool isNumber = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: TextFormField(
        controller: controller,
        decoration: InputDecoration(
          labelText: label, border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          filled: true, fillColor: Colors.white, contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          prefixText: isCurrency ? 'RM ' : null,
        ),
        keyboardType: isNumber || isCurrency ? TextInputType.numberWithOptions(decimal: isCurrency) : TextInputType.text,
        inputFormatters: isNumber && !isCurrency ? [FilteringTextInputFormatter.digitsOnly]
            : (isCurrency ? [FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}'))] : []),
        validator: (v) {
          if (v == null || v.isEmpty) {
            if (label == 'Price' && controller.text.isEmpty) return null;
            return 'Please enter $label';
          }
          if (isCurrency || isNumber) {
            final n = num.tryParse(v);
            if (n == null) return 'Valid number';
            if (n < 0) return 'Cannot be negative';
            if (isNumber && label.contains('Quantity') && n == 0 && controller == _newBatchQuantityController) { // Only for ADDING new
              return 'Quantity must be > 0';
            }
          }
          return null;
        },
      ),
    );
  }

  bool isSameDay(DateTime? a, DateTime? b) {
    if (a == null || b == null) return false;
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }
}