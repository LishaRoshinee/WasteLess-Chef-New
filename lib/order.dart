// order.dart
import 'package:flutter/material.dart';
import 'package:intl/intl.dart'; // For date formatting
import 'package:url_launcher/url_launcher.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart' as geo;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'session_manager.dart'; // Assuming SessionManager.getUserId() and isLoggedIn() exist
import 'bottom_bar.dart'; // If you want the bottom bar
import 'package:another_flushbar/flushbar.dart'; // Import for Flushbar

class OrderPage extends StatefulWidget {
  final Map<String, dynamic> foodBank; // Passed from DonationPage
  final String pickupAddress;       // User's current pickup address from DonationPage

  const OrderPage({
    Key? key,
    required this.foodBank,
    required this.pickupAddress,
  }) : super(key: key);

  @override
  _OrderPageState createState() => _OrderPageState();
}

class _OrderPageState extends State<OrderPage> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _pickupController;
  late TextEditingController _descriptionController;
  DateTime? _selectedDateTime; // Combined Date and Time

  List<Map<String, dynamic>> _userInventoryItems = []; // All items from user's inventory
  List<Map<String, dynamic>> _eligibleItemsToDonate = []; // Filtered items based on food bank

  Map<int, int> _selectedQuantities = {};
  Map<int, TextEditingController> _quantityInputControllers = {};

  bool _isLoadingFoodItems = true;
  bool _isSubmitting = false;
  bool _isUpdatingLocation = false;

  String _baseApiUrl = '';
  String _baseImageUrl = '';


  @override
  void initState() {
    super.initState();
    _pickupController = TextEditingController(text: widget.pickupAddress);
    _descriptionController = TextEditingController();
    _selectedDateTime = DateTime.now().add(Duration(hours: 1));

    _loadApiConfig().then((_) {
      if (_baseApiUrl.isNotEmpty && SessionManager.isLoggedIn()) {
        _fetchUserFoodItems();
      } else {
        if (mounted) {
          setState(() => _isLoadingFoodItems = false);
          if (!SessionManager.isLoggedIn()){
            _showFlushbar(context, 'Please log in to see your inventory.', Colors.redAccent);
          } else if (_baseApiUrl.isEmpty) {
            _showFlushbar(context, 'Server configuration error. Cannot load items.', Colors.redAccent);
          }
        }
      }
    });
  }

  // --- MODIFIED FUNCTION ---
  // Changed return type from 'void' to 'Future<dynamic>' to allow awaiting.
  Future<dynamic> _showFlushbar(BuildContext context, String message, Color color, {Duration? duration = const Duration(seconds: 3)}) {
    if (!Navigator.of(context).mounted) return Future.value();

    // Return the Future from the .show() method
    return Flushbar(
      message: message,
      duration: duration,
      flushbarPosition: FlushbarPosition.TOP,
      backgroundColor: color,
      margin: const EdgeInsets.all(10),
      borderRadius: BorderRadius.circular(8),
      isDismissible: duration != null, // Only dismissible if it's not a loading indicator
      showProgressIndicator: duration == null, // Show progress if duration is null (loading)
      progressIndicatorBackgroundColor: Colors.white,
    ).show(context);
  }

  Future<void> _loadApiConfig() async {
    await dotenv.load(fileName: ".env");
    String? env = dotenv.env['ENVIRONMENT'];
    String? serverIp = env == 'dev' ? dotenv.env['DB_HOST_EMU'] : dotenv.env['DB_HOST_IP'];

    if (serverIp != null && serverIp.isNotEmpty) {
      if (mounted) {
        setState(() {
          _baseApiUrl = 'http://$serverIp/waste_less_chef/item_donate.php'; // Ensure this is correct
          _baseImageUrl = 'http://$serverIp/waste_less_chef/';
        });
      }
    } else {
      print("OrderPage: Server IP for API is not configured.");
      if(mounted){
        _showFlushbar(context, 'Server configuration error loading API details.', Colors.redAccent);
      }
    }
  }

  String? getFullImageUrl(String? relativePath) {
    if (_baseImageUrl.isNotEmpty && relativePath != null && relativePath.isNotEmpty) {
      if(_baseImageUrl.endsWith('/') && relativePath.startsWith('/')){
        return _baseImageUrl + relativePath.substring(1);
      } else if(!_baseImageUrl.endsWith('/') && !relativePath.startsWith('/')) {
        return '$_baseImageUrl/$relativePath';
      } else {
        return _baseImageUrl + relativePath;
      }
    }
    return null;
  }

  // --- MODIFIED FUNCTION WITH DEBUGGING ---
  Future<void> _fetchUserFoodItems() async {
    if (!SessionManager.isLoggedIn() || SessionManager.getUserId() == null || _baseApiUrl.isEmpty) {
      if (mounted) setState(() => _isLoadingFoodItems = false);
      return;
    }

    if (mounted) setState(() => _isLoadingFoodItems = true);
    try {
      final foodBankCategories = widget.foodBank['AcceptedFoodCategories']?.toString() ?? '';
      print("--- DEBUG: CHECKING CATEGORIES ---");
      print("Value from widget.foodBank['AcceptedFoodCategories']: '$foodBankCategories'");
      print("---------------------------------");
      final Uri uri = Uri.parse('$_baseApiUrl?action=get_user_food_items&user_id=${SessionManager.getUserId()}&categories=${Uri.encodeComponent(foodBankCategories)}');
      print("Full request URL being sent to server: $uri");
      final response = await http.get(uri);

      if (mounted) {
        if (response.statusCode == 200) {
          if (response.body.trim().startsWith('<')) {
            print('PHP Error Output when fetching food items: ${response.body}');
            _showFlushbar(context, 'Server error when loading inventory. Check server logs.', Colors.redAccent);
            setState(() {
              _userInventoryItems = [];
              _eligibleItemsToDonate = [];
            });
            return;
          }

          final data = json.decode(response.body);
          if (data['success'] == true && data['food_items'] != null) {
            setState(() {
              _userInventoryItems = List<Map<String, dynamic>>.from(data['food_items']);
              _filterEligibleItems();
            });
          } else {
            print('Failed to fetch food items (API success false or no items): ${data['message']}');
            _showFlushbar(context, data['message'] ?? 'Could not load your inventory items.', Colors.redAccent);
            setState(() {
              _eligibleItemsToDonate = [];
            });
          }
        } else {
          print('Error fetching food items - Status: ${response.statusCode}, Body: ${response.body}');
          _showFlushbar(context, 'Error loading inventory: Server responded with ${response.statusCode}', Colors.redAccent);
        }
      }
    } catch (e) {
      print('Exception fetching food items: $e');
      if (mounted) {
        _showFlushbar(context, 'An error occurred while loading items. Please check server logs.', Colors.redAccent);
      }
    } finally {
      if (mounted) setState(() => _isLoadingFoodItems = false);
    }
  }

  void _filterEligibleItems() {
    if (mounted) {
      setState(() {
        _eligibleItemsToDonate = _userInventoryItems.where((item) {
          final int totalQuantity = item['TotalQuantity'] != null ? int.tryParse(item['TotalQuantity'].toString()) ?? 0 : 0;
          return totalQuantity > 0;
        }).toList();

        _quantityInputControllers.forEach((key, controller) => controller.dispose());
        _quantityInputControllers.clear();
        _selectedQuantities.clear();

        for (var item in _eligibleItemsToDonate) {
          final foodId = item['FoodID'] as int;
          final int maxQty = item['TotalQuantity'] != null ? int.tryParse(item['TotalQuantity'].toString()) ?? 0 : 0;
          _selectedQuantities[foodId] = maxQty > 0 ? 1 : 0;
          _quantityInputControllers[foodId] = TextEditingController(text: _selectedQuantities[foodId].toString());
        }
      });
    }
  }

  void _removeItemFromDonation(Map<String, dynamic> itemToRemove) {
    if (mounted) {
      setState(() {
        final foodId = itemToRemove['FoodID'] as int;
        _eligibleItemsToDonate.removeWhere((item) => item['FoodID'] == foodId);
        _selectedQuantities.remove(foodId);
        _quantityInputControllers[foodId]?.dispose();
        _quantityInputControllers.remove(foodId);
      });
      _showFlushbar(context, "${itemToRemove['Name']} removed from donation list.", Colors.green);
    }
  }


  Future<void> _selectDateTime(BuildContext context) async {
    final DateTime? pickedDate = await showDatePicker(
      context: context,
      initialDate: _selectedDateTime ?? DateTime.now().add(const Duration(days: 1)),
      firstDate: DateTime.now(),
      lastDate: DateTime(DateTime.now().year + 1),
    );

    if (pickedDate != null) {
      final TimeOfDay? pickedTime = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(_selectedDateTime ?? DateTime.now().add(const Duration(hours:1))),
      );
      if (pickedTime != null) {
        if (mounted) {
          setState(() {
            _selectedDateTime = DateTime(
              pickedDate.year,
              pickedDate.month,
              pickedDate.day,
              pickedTime.hour,
              pickedTime.minute,
            );
          });
        }
      }
    }
  }
  Future<void> _updateCurrentLocation() async {
    if (_isUpdatingLocation) return;
    if(mounted) setState(() => _isUpdatingLocation = true);

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if(mounted) _showFlushbar(context, 'Please enable location services.', Colors.redAccent);
        setState(() => _isUpdatingLocation = false); return;
      }
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          if(mounted) _showFlushbar(context, 'Location permission denied.', Colors.redAccent);
          setState(() => _isUpdatingLocation = false); return;
        }
      }
      if (permission == LocationPermission.deniedForever) {
        if(mounted) _showFlushbar(context, 'Location permission permanently denied.', Colors.redAccent);
        setState(() => _isUpdatingLocation = false); return;
      }

      Position position = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);
      List<geo.Placemark> placemarks = await geo.placemarkFromCoordinates(position.latitude, position.longitude);

      if (placemarks.isNotEmpty) {
        String address = _formatPlacemark(placemarks.first);
        if (mounted) {
          setState(() {
            _pickupController.text = address;
          });
        }
      }
    } catch (e) {
      print('Error getting current location: $e');
      if(mounted) _showFlushbar(context, 'Error updating location.', Colors.redAccent);
    } finally {
      if(mounted) setState(() => _isUpdatingLocation = false);
    }
  }

  String _formatPlacemark(geo.Placemark place) {
    return [place.street, place.subLocality, place.locality, place.administrativeArea, place.postalCode, place.country]
        .where((part) => part != null && part.isNotEmpty)
        .join(', ');
  }

  Future<void> _submitDonation() async {
    if (!SessionManager.isLoggedIn() || SessionManager.getUserId() == null) {
      if (mounted) {
        _showFlushbar(context, 'Please log in to submit a donation.', Colors.redAccent);
      }
      return;
    }

    if (!_formKey.currentState!.validate()) {
      return;
    }
    if (_selectedDateTime == null) {
      _showFlushbar(context, 'Please select a pickup date and time.', Colors.redAccent);
      return;
    }
    if (_selectedDateTime!.isBefore(DateTime.now().subtract(const Duration(minutes: 1)))) {
      _showFlushbar(context, 'Pickup date and time cannot be in the past.', Colors.redAccent);
      return;
    }

    List<Map<String, dynamic>> itemsToActuallyDonate = [];
    for (var eligibleItem in _eligibleItemsToDonate) {
      final foodId = eligibleItem['FoodID'] as int;
      final quantity = _selectedQuantities[foodId] ?? 0;
      if (quantity > 0) {
        itemsToActuallyDonate.add({
          'FoodID': foodId,
          'Quantity': quantity,
          'Name': eligibleItem['Name'],
          'ExpiryDate': eligibleItem['Expiry_Date'],
        });
      }
    }

    if (itemsToActuallyDonate.isEmpty) {
      _showFlushbar(context, 'Please select at least one item and quantity to donate.', Colors.redAccent);
      return;
    }

    if (mounted) setState(() => _isSubmitting = true);

    try {
      final Uri uri = Uri.parse(_baseApiUrl);
      final String? userIdString = SessionManager.getUserId()?.toString();
      if (userIdString == null) {
        throw Exception("User ID is null even after login check.");
      }

      final Map<String, String> body = {
        'action': 'submit_donation',
        'user_id': userIdString,
        'food_bank_id': widget.foodBank['FoodBankID'].toString(),
        'pickup_location': _pickupController.text,
        'drop_off_location': widget.foodBank['Location'] ?? 'N/A',
        'donation_date': DateFormat('yyyy-MM-dd HH:mm:ss').format(_selectedDateTime!),
        'description': _descriptionController.text,
        'donated_items': json.encode(itemsToActuallyDonate),
      };

      Map<String, String> headers = {
        'Content-Type': 'application/x-www-form-urlencoded',
      };
      if (SessionManager.authToken != null) {
        headers['Authorization'] = 'Bearer ${SessionManager.authToken}';
      }

      final response = await http.post(
        uri,
        headers: headers,
        body: body,
      );

      if (mounted) {
        if (response.body.trim().startsWith('<')) {
          _showFlushbar(context, 'Server error during submission. Check server logs.', Colors.redAccent);
          return;
        }
        final responseData = json.decode(response.body);
        if (response.statusCode == 200 && responseData['success'] == true) {
          // --- FIX APPLIED HERE ---
          // Await the flushbar before popping.
          await _showFlushbar(context, responseData['message'] ?? 'Donation submitted successfully!', Colors.green);
          // Add a mounted check as a safeguard after an await.
          if (mounted) {
            Navigator.pop(context, true);
          }
        } else {
          _showFlushbar(context, responseData['message'] ?? 'Failed to submit donation. Status: ${response.statusCode}', Colors.redAccent);
        }
      }
    } catch (e) {
      if (mounted) {
        _showFlushbar(context, 'An error occurred: ${e.toString()}', Colors.redAccent);
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }
  Future<void> _callFoodBank() async {
    final phoneNumber = widget.foodBank['Phone']?.toString();
    if (phoneNumber != null && phoneNumber.isNotEmpty) {
      final Uri launchUri = Uri(scheme: 'tel', path: phoneNumber);
      try {
        if (await canLaunchUrl(launchUri)) {
          await launchUrl(launchUri);
        } else {
          if(mounted) _showFlushbar(context, 'Could not launch phone call to $phoneNumber', Colors.redAccent);
        }
      } catch (e) {
        if(mounted) _showFlushbar(context, 'Error launching phone call: $e', Colors.redAccent);
      }
    }
  }

  Future<void> _getDirectionsFoodBank() async {
    final address = widget.foodBank['Location']?.toString();
    if (address != null && address.isNotEmpty) {
      final String googleMapsUrl = "https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(address)}";
      final Uri launchUri = Uri.parse(googleMapsUrl);
      try {
        if (await canLaunchUrl(launchUri)) {
          await launchUrl(launchUri, mode: LaunchMode.externalApplication);
        } else {
          if(mounted) _showFlushbar(context, 'Could not open maps for $address', Colors.redAccent);
        }
      } catch (e) {
        if(mounted) _showFlushbar(context, 'Error opening maps: $e', Colors.redAccent);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final String? foodBankImageUrl = getFullImageUrl(widget.foodBank['FoodbankImage']?.toString());
    final foodBankCategoriesString = widget.foodBank['AcceptedFoodCategories']?.toString() ?? '';
    final acceptedCategoriesList = foodBankCategoriesString.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

    return Scaffold(
      backgroundColor: Colors.grey[50],
      appBar: AppBar(
        backgroundColor: const Color(0xFF5A8F7B),
        title: const Text('Schedule Donation',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Card(
                elevation: 2,
                margin: EdgeInsets.only(bottom: 20),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (foodBankImageUrl != null)
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.network(
                                foodBankImageUrl,
                                width: 80, height: 80, fit: BoxFit.cover,
                                errorBuilder: (ctx, err, st) => Container(width: 80, height: 80, color: Colors.grey[200], child: Icon(Icons.business, size: 40, color: Colors.grey[400])),
                              ),)
                          else
                            Container(width: 80, height: 80, decoration: BoxDecoration(color: Colors.grey[200], borderRadius: BorderRadius.circular(8)), child: Icon(Icons.business, size: 40, color: Colors.grey[400])),
                          SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.foodBank['Name'] ?? 'Food Bank',
                                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF5A8F7B)),),
                                SizedBox(height: 4),
                                _buildInfoRow(Icons.location_on_outlined, widget.foodBank['Location'] ?? 'N/A', iconColor: Colors.grey[600]!),
                                if (widget.foodBank['Phone'] != null && widget.foodBank['Phone'].toString().isNotEmpty)
                                  _buildInfoRow(Icons.phone_outlined, widget.foodBank['Phone'].toString(), iconColor: Colors.grey[600]!),
                              ],),),
                        ],),
                      SizedBox(height: 12),
                      if (widget.foodBank['OperatingHours'] != null && widget.foodBank['OperatingHours'].toString().isNotEmpty)
                        _buildInfoRow(Icons.access_time_outlined, "Hours: ${widget.foodBank['OperatingHours']}", iconColor: Colors.grey[600]!),
                      if (acceptedCategoriesList.isNotEmpty)
                        _buildInfoRow(Icons.fastfood_outlined, 'Accepts: ${acceptedCategoriesList.join(', ')}', iconColor: Colors.grey[600]!),
                      SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          TextButton.icon(
                            icon: Icon(Icons.phone, color: Color(0xFF5A8F7B)),
                            label: Text('Call', style: TextStyle(color: Color(0xFF5A8F7B))),
                            onPressed: _callFoodBank,
                          ),
                          TextButton.icon(
                            icon: Icon(Icons.directions, color: Color(0xFF5A8F7B)),
                            label: Text('Directions', style: TextStyle(color: Color(0xFF5A8F7B))),
                            onPressed: _getDirectionsFoodBank,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              _buildSectionTitle('Your Pickup Details'),
              TextFormField(
                controller: _pickupController,
                decoration: InputDecoration(
                  labelText: 'Pickup Address',
                  hintText: 'Enter your full address',
                  prefixIcon: Icon(Icons.home_outlined, color: Color(0xFF5A8F7B)),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  suffixIcon: IconButton(
                    icon: _isUpdatingLocation
                        ? SizedBox(width:20, height:20, child: CircularProgressIndicator(strokeWidth: 2.0))
                        : Icon(Icons.my_location, color: Colors.green),
                    tooltip: 'Use Current Location',
                    onPressed: _updateCurrentLocation,
                  ),
                ),
                validator: (value) => (value == null || value.isEmpty) ? 'Please enter pickup address' : null,
                maxLines: null,
              ),
              SizedBox(height: 16),
              InkWell(
                onTap: () => _selectDateTime(context),
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: 'Preferred Pickup Date & Time',
                    prefixIcon: Icon(Icons.calendar_today_outlined, color: Color(0xFF5A8F7B)),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: Text(
                    _selectedDateTime == null
                        ? 'Tap to select'
                        : DateFormat('EEE, MMM dd, yyyy  hh:mm a').format(_selectedDateTime!),
                    style: TextStyle(fontSize: 16),
                  ),
                ),
              ),
              SizedBox(height: 20),

              _buildSectionTitle('Items to Donate'),
              _isLoadingFoodItems
                  ? Center(child: Padding(padding: const EdgeInsets.all(16.0), child: CircularProgressIndicator()))
                  : _eligibleItemsToDonate.isEmpty
                  ? Card(
                color: Colors.orange[50],
                elevation: 0,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: BorderSide(color: Colors.orange[200]!)
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Text(
                    acceptedCategoriesList.isEmpty
                        ? 'No donatable items found in your inventory. Add items via the Inventory tab.'
                        : 'None of your available inventory items match the accepted categories for this food bank (${acceptedCategoriesList.join(", ")}).',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.orange[800], fontSize: 15),
                  ),
                ),
              )
                  : ListView.builder(
                shrinkWrap: true,
                physics: NeverScrollableScrollPhysics(),
                itemCount: _eligibleItemsToDonate.length,
                itemBuilder: (context, index) {
                  final item = _eligibleItemsToDonate[index];
                  return Dismissible(
                    key: Key(item['FoodID'].toString() + DateTime.now().millisecondsSinceEpoch.toString()),
                    direction: DismissDirection.endToStart,
                    onDismissed: (direction) {
                      _removeItemFromDonation(item);
                    },
                    background: Container(
                      color: Colors.redAccent,
                      padding: EdgeInsets.symmetric(horizontal: 20),
                      alignment: Alignment.centerRight,
                      child: Icon(Icons.delete_sweep_outlined, color: Colors.white, size: 30),
                    ),
                    child: _buildDonationItemCard(item),
                  );
                },
              ),
              SizedBox(height: 20),

              _buildSectionTitle('Additional Notes (Optional)'),
              TextFormField(
                controller: _descriptionController,
                decoration: InputDecoration(
                  hintText: 'e.g., "Items are in a box by the front door"',
                  prefixIcon: Icon(Icons.notes_outlined, color: Color(0xFF5A8F7B)),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                ),
                maxLines: 3,
              ),
              SizedBox(height: 30),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  icon: Icon(Icons.send_outlined, color: Colors.white),
                  label: Text('Submit Donation Request', style: TextStyle(fontSize: 16, color: Colors.white)),
                  onPressed: _isSubmitting ? null : _submitDonation,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Color(0xFF5A8F7B),
                    padding: EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    elevation: 3,
                  ),
                ),
              ),
              if (_isSubmitting) Padding(padding: const EdgeInsets.all(12.0), child: Center(child: CircularProgressIndicator())),
              SizedBox(height: 20),
            ],
          ),
        ),
      ),
      bottomNavigationBar: BottomBar(selectedIndex: 3),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12.0, top: 10.0),
      child: Text(title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: Color(0xFF333333))),
    );
  }


  Widget _buildDonationItemCard(Map<String, dynamic> item) {
    final foodId = item['FoodID'] as int;
    final maxQuantity = item['TotalQuantity'] != null ? int.tryParse(item['TotalQuantity'].toString()) ?? 0 : 0;

    if (_quantityInputControllers[foodId] == null) {
      _quantityInputControllers[foodId] = TextEditingController(text: (_selectedQuantities[foodId] ?? (maxQuantity > 0 ? 1 : 0) ).toString());
    } else {
      _quantityInputControllers[foodId]!.text = (_selectedQuantities[foodId] ?? (maxQuantity > 0 ? 1 : 0)).toString();
    }
    final currentSelectedQty = _selectedQuantities[foodId] ?? (maxQuantity > 0 ? 1 : 0);

    return Card(
      elevation: 2,
      margin: EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Row(
          children: [
            if (item['FoodItemImage'] != null && item['FoodItemImage'].isNotEmpty)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(
                  getFullImageUrl(item['FoodItemImage'])!,
                  width: 70, height: 70, fit: BoxFit.cover,
                  errorBuilder: (c,e,s) => Container(width:70, height:70, decoration: BoxDecoration(color: Colors.grey[200], borderRadius: BorderRadius.circular(8)), child: Icon(Icons.image_not_supported_outlined, color: Colors.grey[400], size: 35)),
                  loadingBuilder: (context, child, loadingProgress) {
                    if (loadingProgress == null) return child;
                    return Container(width:70, height:70, decoration: BoxDecoration(color: Colors.grey[200], borderRadius: BorderRadius.circular(8)), child: Center(child: CircularProgressIndicator(strokeWidth: 2.0, value: loadingProgress.expectedTotalBytes != null ? loadingProgress.cumulativeBytesLoaded / loadingProgress.expectedTotalBytes! : null)));
                  },
                ),
              )
            else
              Container(width:70, height:70, decoration: BoxDecoration(color: Colors.grey[200], borderRadius: BorderRadius.circular(8)), child: Icon(Icons.fastfood_outlined, color: Colors.grey[400], size: 35)),
            SizedBox(width: 15),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item['Name'] ?? 'Unknown Item', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5, color: Color(0xFF444444))),
                  SizedBox(height: 5),
                  Text('Category: ${item['Category'] ?? 'N/A'}', style: TextStyle(fontSize: 13.5, color: Colors.grey[600])),
                  if (item['Expiry_Date'] != null)
                    Text('Expires: ${DateFormat('dd MMM yyyy').format(DateTime.parse(item['Expiry_Date']))}', style: TextStyle(fontSize: 13.5, color: Colors.deepOrange[600], fontWeight: FontWeight.w500)),
                  Text('Available: $maxQuantity ${item['MeasurementType'] == 'Packaged' ? 'pkg' : (maxQuantity == 1 ? 'unit' : 'units')}', style: TextStyle(fontSize: 13.5, color: Colors.blueGrey[700])),
                ],
              ),
            ),
            SizedBox(width: 10),
            if (maxQuantity > 0)
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    height: 30,
                    child: IconButton(
                      icon: Icon(Icons.add_circle_outline, color: Colors.green[600], size: 22),
                      padding: EdgeInsets.zero,
                      constraints: BoxConstraints(),
                      onPressed: currentSelectedQty < maxQuantity ? () {
                        if (mounted) setState(() {
                          _selectedQuantities[foodId] = currentSelectedQty + 1;
                          _quantityInputControllers[foodId]!.text = _selectedQuantities[foodId].toString();
                          _quantityInputControllers[foodId]!.selection = TextSelection.fromPosition(TextPosition(offset: _quantityInputControllers[foodId]!.text.length));
                        });
                      } : null,
                    ),
                  ),
                  Container(
                    width: 40,
                    height: 35,
                    alignment: Alignment.center,
                    child: TextFormField(
                      controller: _quantityInputControllers[foodId],
                      textAlign: TextAlign.center,
                      keyboardType: TextInputType.number,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(vertical: 2),
                        isDense: true,
                      ),
                      onChanged: (value) {
                        int newQty = int.tryParse(value) ?? 0;
                        if (newQty < 0) newQty = 0;
                        if (newQty > maxQuantity) newQty = maxQuantity;

                        if (mounted) {
                          if (_selectedQuantities[foodId] != newQty) {
                            setState(() {
                              _selectedQuantities[foodId] = newQty;
                            });
                          }
                          if (_quantityInputControllers[foodId]!.text != newQty.toString()){
                            final oldSelection = _quantityInputControllers[foodId]!.selection;
                            _quantityInputControllers[foodId]!.text = newQty.toString();
                            try {
                              _quantityInputControllers[foodId]!.selection = oldSelection.start > newQty.toString().length || oldSelection.end > newQty.toString().length ?
                              TextSelection.fromPosition(TextPosition(offset: newQty.toString().length)) : oldSelection;
                            } catch (e) {
                              _quantityInputControllers[foodId]!.selection = TextSelection.fromPosition(TextPosition(offset: newQty.toString().length));
                            }
                          }
                        }
                      },
                    ),
                  ),
                  SizedBox(
                    height: 30,
                    child: IconButton(
                      icon: Icon(Icons.remove_circle_outline, color: Colors.redAccent[400], size: 22),
                      padding: EdgeInsets.zero,
                      constraints: BoxConstraints(),
                      onPressed: currentSelectedQty > 0 ? () {
                        if (mounted) setState(() {
                          _selectedQuantities[foodId] = currentSelectedQty - 1;
                          _quantityInputControllers[foodId]!.text = _selectedQuantities[foodId].toString();
                          _quantityInputControllers[foodId]!.selection = TextSelection.fromPosition(TextPosition(offset: _quantityInputControllers[foodId]!.text.length));
                        });
                      } : null,
                    ),
                  ),
                ],
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8.0),
                child: Text("OUT\nOF\nSTOCK", style: TextStyle(color: Colors.red[700], fontWeight: FontWeight.bold, fontSize: 11, height: 1.1), textAlign: TextAlign.center,),
              )
          ],
        ),
      ),
    );
  }

  Widget _buildInfoRow(IconData icon, String text, {Color iconColor = const Color(0xFF5A8F7B)}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: iconColor),
          SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(fontSize: 14, color: Colors.grey[700]))),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _pickupController.dispose();
    _descriptionController.dispose();
    _quantityInputControllers.forEach((_, controller) => controller.dispose());
    super.dispose();
  }
}