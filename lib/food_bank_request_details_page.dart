// food_bank_request_details_page.dart
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart' as geo;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:waste_less_chef/session_manager.dart';
import 'package:another_flushbar/flushbar.dart'; // Import for Flushbar

class FoodBankRequestDetailsPage extends StatefulWidget {
  final Map<String, dynamic> foodBank;
  final String requesterAddress;

  const FoodBankRequestDetailsPage({
    Key? key,
    required this.foodBank,
    required this.requesterAddress,
  }) : super(key: key);

  @override
  _FoodBankRequestDetailsPageState createState() => _FoodBankRequestDetailsPageState();
}

class _FoodBankRequestDetailsPageState extends State<FoodBankRequestDetailsPage> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _requesterAddressController;
  late TextEditingController _requesterNameController;
  late TextEditingController _requesterPhoneController;
  late TextEditingController _requesterEmailController; // Added
  late TextEditingController _reasonController;
  DateTime? _selectedPickupDateTime;

  List<Map<String, dynamic>> _availableItems = [];
  Map<int, int> _selectedQuantities = {}; // Key: available_item_id, Value: quantity
  Map<int, TextEditingController> _quantityInputControllers = {};

  bool _isLoadingAvailableItems = true;
  bool _isSubmittingRequest = false;
  bool _isUpdatingLocation = false;

  String _baseApiUrl = '';
  String _baseImageUrl = '';

  @override
  void initState() {
    super.initState();
    _requesterAddressController = TextEditingController(text: widget.requesterAddress);
    _requesterNameController = TextEditingController();
    _requesterPhoneController = TextEditingController();
    _requesterEmailController = TextEditingController(); // Initialized
    _reasonController = TextEditingController();
    _selectedPickupDateTime = DateTime.now().add(Duration(hours: 2)); // Default pickup time

    _loadApiConfig().then((_) {
      if (_baseApiUrl.isNotEmpty) {
        _fetchAvailableItems();
      } else {
        if (mounted) {
          setState(() => _isLoadingAvailableItems = false);
          _showFlushbar(context, 'Server configuration error. Cannot load items.', Colors.redAccent);
        }
      }
    });
  }

  @override
  void dispose() {
    _requesterAddressController.dispose();
    _requesterNameController.dispose();
    _requesterPhoneController.dispose();
    _requesterEmailController.dispose(); // Disposed
    _reasonController.dispose();
    _quantityInputControllers.forEach((_, controller) => controller.dispose());
    super.dispose();
  }

  // --- MODIFIED FUNCTION ---
  // Changed return type from 'void' to 'Future<dynamic>' to allow awaiting.
  Future<dynamic> _showFlushbar(BuildContext context, String message, Color color, {Duration? duration = const Duration(seconds: 3)}) {
    if (!Navigator.of(context).mounted) return Future.value();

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
        _baseApiUrl = 'http://$serverIp/waste_less_chef/food_request_api.php';
        _baseImageUrl = 'http://$serverIp/waste_less_chef/';
        print('FoodBankRequestDetailsPage: API URL: $_baseApiUrl');
      }
    } else {
      if (mounted) {
        _showFlushbar(context, 'Server configuration error loading API details.', Colors.redAccent);
      }
    }
  }

  String? getFullImageUrl(String? relativePath) {
    if (_baseImageUrl.isNotEmpty && relativePath != null && relativePath.isNotEmpty) {
      if (_baseImageUrl.endsWith('/') && relativePath.startsWith('/')) {
        return _baseImageUrl + relativePath.substring(1);
      } else if (!_baseImageUrl.endsWith('/') && !relativePath.startsWith('/')) {
        return '$_baseImageUrl/$relativePath';
      } else {
        return _baseImageUrl + relativePath;
      }
    }
    return null;
  }

  Future<void> _fetchAvailableItems() async {
    if (_baseApiUrl.isEmpty || widget.foodBank['FoodBankID'] == null) {
      if (mounted) {
        setState(() => _isLoadingAvailableItems = false);
        _showFlushbar(context, 'Configuration error: Cannot determine Food Bank or API endpoint.', Colors.redAccent);
      }
      print('FoodBankRequestDetailsPage: _fetchAvailableItems: Base API URL or FoodBankID is null/empty. FoodBankID: ${widget.foodBank['FoodBankID']}');
      return;
    }

    final foodBankId = widget.foodBank['FoodBankID'];
    print('FoodBankRequestDetailsPage: Fetching available items for FoodBankID: $foodBankId');

    if (mounted) setState(() => _isLoadingAvailableItems = true);
    try {
      final Uri uri = Uri.parse('$_baseApiUrl?action=get_available_items&food_bank_id=$foodBankId');
      print('FoodBankRequestDetailsPage: Calling API: $uri');

      final response = await http.get(uri);

      print('-----------------------------------------------------------------');
      print('FoodBankRequestDetailsPage: RAW RESPONSE from get_available_items (FoodBankID: $foodBankId)');
      print('Status Code: ${response.statusCode}');
      print('Response Body:');
      print(response.body);
      print('-----------------------------------------------------------------');

      if (mounted) {
        if (response.statusCode == 200) {
          if (response.body.trim().startsWith('<')) {
            print('FoodBankRequestDetailsPage: Server error detected in response (likely HTML/PHP error page).');
            _showFlushbar(context, 'Server error when loading items. Please check server logs.', Colors.redAccent);
            setState(() {
              _availableItems = [];
            });
            return;
          }

          dynamic data;
          try {
            data = json.decode(response.body);
          } catch (e) {
            print('FoodBankRequestDetailsPage: Error decoding JSON: $e');
            print('FoodBankRequestDetailsPage: Faulty JSON string was: ${response.body}');
            _showFlushbar(context, 'Error parsing item data from server.', Colors.redAccent);
            setState(() {
              _availableItems = [];
            });
            return;
          }

          if (data is List) {
            print('FoodBankRequestDetailsPage: Successfully decoded response. Number of items from API: ${data.length}');
            List<Map<String, dynamic>> tempAvailableItems = [];
            Map<int, int> tempSelectedQuantities = {};
            Map<int, TextEditingController> tempQuantityInputControllers = {};

            for (var itemData in data) {
              if (itemData is Map<String, dynamic>) {
                final dynamic itemIdRaw = itemData['available_item_id'];
                final dynamic maxQtyRaw = itemData['available_quantity'];

                if (itemIdRaw == null) {
                  print("FoodBankRequestDetailsPage: Skipping item due to null 'available_item_id': $itemData");
                  continue;
                }

                final int itemId = int.tryParse(itemIdRaw.toString()) ?? -1;
                if (itemId == -1) {
                  print("FoodBankRequestDetailsPage: Failed to parse 'available_item_id' for item: $itemData");
                  continue;
                }

                final double maxQtyDouble = double.tryParse(maxQtyRaw.toString()) ?? 0.0;

                tempAvailableItems.add(Map<String, dynamic>.from(itemData)
                  ..['available_item_id'] = itemId
                  ..['available_quantity'] = maxQtyDouble
                );
                tempSelectedQuantities[itemId] = 0;
                tempQuantityInputControllers[itemId] = TextEditingController(text: '0');
              } else {
                print("FoodBankRequestDetailsPage: Skipping non-map item in list: $itemData");
              }
            }

            _quantityInputControllers.forEach((_, controller) => controller.dispose());

            setState(() {
              _availableItems = tempAvailableItems;
              _selectedQuantities = tempSelectedQuantities;
              _quantityInputControllers = tempQuantityInputControllers;
            });
          } else if (data is Map && data.containsKey('success') && data['success'] == false) {
            print('FoodBankRequestDetailsPage: API returned success=false. Message: ${data['message']}');
            _showFlushbar(context, data['message'] ?? 'Could not load available items.', Colors.redAccent);
            setState(() {
              _availableItems = [];
            });
          } else {
            print('FoodBankRequestDetailsPage: Unexpected format for available items. Data type: ${data.runtimeType}. Data: $data');
            _showFlushbar(context, 'Unexpected format for available items received from server.', Colors.redAccent);
            setState(() {
              _availableItems = [];
            });
          }
        } else {
          print('FoodBankRequestDetailsPage: Error loading items. Status Code: ${response.statusCode}. Body: ${response.body}');
          _showFlushbar(context, 'Error loading items: Server responded with ${response.statusCode}', Colors.redAccent);
          setState(() {
            _availableItems = [];
          });
        }
      }
    } catch (e, s) {
      if (mounted) {
        print('FoodBankRequestDetailsPage: Exception in _fetchAvailableItems: $e');
        print('FoodBankRequestDetailsPage: Stack trace: $s');
        _showFlushbar(context, 'An error occurred while loading items: ${e.toString()}', Colors.redAccent);
        setState(() {
          _availableItems = [];
        });
      }
    } finally {
      if (mounted) setState(() => _isLoadingAvailableItems = false);
    }
  }


  Future<void> _selectPickupDateTime(BuildContext context) async {
    final DateTime? pickedDate = await showDatePicker(
      context: context,
      initialDate: _selectedPickupDateTime ?? DateTime.now().add(const Duration(days: 1)),
      firstDate: DateTime.now(),
      lastDate: DateTime(DateTime.now().year + 1),
    );
    if (pickedDate != null) {
      final TimeOfDay? pickedTime = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(_selectedPickupDateTime ?? DateTime.now().add(const Duration(hours: 1))),
      );
      if (pickedTime != null) {
        if (mounted) {
          setState(() {
            _selectedPickupDateTime = DateTime(
              pickedDate.year, pickedDate.month, pickedDate.day,
              pickedTime.hour, pickedTime.minute,
            );
          });
        }
      }
    }
  }

  Future<void> _updateCurrentLocation() async {
    if (_isUpdatingLocation) return;
    if (mounted) setState(() => _isUpdatingLocation = true);
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) _showFlushbar(context, 'Please enable location services.', Colors.redAccent);
        setState(() => _isUpdatingLocation = false);
        return;
      }
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          if (mounted) _showFlushbar(context, 'Location permission denied.', Colors.redAccent);
          setState(() => _isUpdatingLocation = false);
          return;
        }
      }
      if (permission == LocationPermission.deniedForever) {
        if (mounted) _showFlushbar(context, 'Location permission permanently denied.', Colors.redAccent);
        setState(() => _isUpdatingLocation = false);
        return;
      }

      Position position = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high);
      List<geo.Placemark> placemarks = await geo.placemarkFromCoordinates(
          position.latitude, position.longitude);
      if (placemarks.isNotEmpty) {
        String address = _formatPlacemark(placemarks.first);
        if (mounted) setState(() => _requesterAddressController.text = address);
      }
    } catch (e) {
      if (mounted) _showFlushbar(context, 'Error updating location.', Colors.redAccent);
    } finally {
      if (mounted) setState(() => _isUpdatingLocation = false);
    }
  }

  String _formatPlacemark(geo.Placemark place) {
    return [
      place.street,
      place.subLocality,
      place.locality,
      place.administrativeArea,
      place.postalCode,
      place.country
    ].where((part) => part != null && part.isNotEmpty).join(', ');
  }

  Future<void> _submitFoodRequest() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedPickupDateTime == null) {
      _showFlushbar(context, 'Please select a pickup date and time.', Colors.redAccent);
      return;
    }
    if (_selectedPickupDateTime!.isBefore(DateTime.now().subtract(const Duration(minutes: 1)))) {
      _showFlushbar(context, 'Pickup date and time cannot be in the past.', Colors.redAccent);
      return;
    }

    List<Map<String, dynamic>> itemsToRequest = [];
    _selectedQuantities.forEach((itemId, quantity) {
      if (quantity > 0) {
        itemsToRequest.add({
          'available_item_id': itemId,
          'requested_quantity': quantity,
        });
      }
    });

    if (itemsToRequest.isEmpty) {
      _showFlushbar(context, 'Please select at least one item and quantity to request.', Colors.redAccent);
      return;
    }

    if (mounted) setState(() => _isSubmittingRequest = true);

    try {
      final Uri uri = Uri.parse(_baseApiUrl);
      final String? userIdString = SessionManager.isLoggedIn() ? SessionManager.getUserId()?.toString() : null;

      final Map<String, String> body = {
        'action': 'submit_food_request',
        if (userIdString != null) 'user_id': userIdString,
        'food_bank_id': widget.foodBank['FoodBankID'].toString(),
        'requester_name': _requesterNameController.text,
        'requester_phone': _requesterPhoneController.text,
        'requester_email': _requesterEmailController.text,
        'requester_address': _requesterAddressController.text,
        'reason_for_request': _reasonController.text,
        'pickup_datetime': DateFormat('yyyy-MM-dd HH:mm:ss').format(_selectedPickupDateTime!),
        'requested_items': json.encode(itemsToRequest),
      };

      Map<String, String> headers = {
        'Content-Type': 'application/x-www-form-urlencoded'
      };
      if (SessionManager.isLoggedIn() && SessionManager.authToken != null) {
        headers['Authorization'] = 'Bearer ${SessionManager.authToken}';
      }

      final response = await http.post(uri, headers: headers, body: body);

      if (mounted) {
        if (response.body.trim().startsWith('<')) {
          _showFlushbar(context, 'Server error during submission.', Colors.redAccent);
          return;
        }
        final responseData = json.decode(response.body);
        if ((response.statusCode == 201 || response.statusCode == 200) && responseData['success'] == true) {
          // --- FIX APPLIED HERE ---
          // Await the flushbar to complete before popping
          await _showFlushbar(context, responseData['message'] ?? 'Food request submitted successfully!', Colors.green);
          if (mounted) {
            Navigator.pop(context, true);
          }
        } else {
          _showFlushbar(context, responseData['message'] ?? 'Failed to submit request. Status: ${response.statusCode}', Colors.redAccent);
        }
      }
    } catch (e) {
      if (mounted) {
        _showFlushbar(context, 'An error occurred: ${e.toString()}', Colors.redAccent);
      }
    } finally {
      if (mounted) setState(() => _isSubmittingRequest = false);
    }
  }

  Future<void> _callFoodBank() async {
    String? phoneNumber = widget.foodBank['Phone']?.toString();
    if (phoneNumber != null && phoneNumber.isNotEmpty) {
      final Uri launchUri = Uri(scheme: 'tel', path: phoneNumber);
      if (await canLaunchUrl(launchUri)) {
        await launchUrl(launchUri);
      } else {
        if (mounted) _showFlushbar(context, 'Could not launch dialer for $phoneNumber', Colors.redAccent);
      }
    } else {
      if (mounted) _showFlushbar(context, 'Phone number not available.', Colors.redAccent);
    }
  }

  Future<void> _getDirectionsFoodBank() async {
    String? address = widget.foodBank['Location']?.toString();
    if (address != null && address.isNotEmpty) {
      String query = Uri.encodeComponent(address);
      final Uri mapsUrl = Uri.parse("https://www.google.com/maps/search/?api=1&query=$query");
      if (await canLaunchUrl(mapsUrl)) {
        await launchUrl(mapsUrl, mode: LaunchMode.externalApplication);
      } else {
        if (mounted) _showFlushbar(context, 'Could not open maps for $address', Colors.redAccent);
      }
    } else {
      if (mounted) _showFlushbar(context, 'Address not available.', Colors.redAccent);
    }
  }


  @override
  Widget build(BuildContext context) {
    final String? foodBankImageUrl = getFullImageUrl(widget.foodBank['FoodbankImage']?.toString());

    return Scaffold(
      backgroundColor: Colors.grey[50],
      appBar: AppBar(
        backgroundColor: const Color(0xFF5A8F7B),
        title: Text(
            'Request Food from ${widget.foodBank['Name'] ?? 'Food Bank'}',
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.white)),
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
                            ClipRRect(borderRadius: BorderRadius.circular(8),
                                child: Image.network(
                                    foodBankImageUrl, width: 80,
                                    height: 80,
                                    fit: BoxFit.cover,
                                    errorBuilder: (ctx, err, st) => Container(
                                        width: 80,
                                        height: 80,
                                        color: Colors.grey[200],
                                        child: Icon(Icons.business, size: 40,
                                            color: Colors.grey[400]))))
                          else
                            Container(width: 80,
                                height: 80,
                                decoration: BoxDecoration(
                                    color: Colors.grey[200],
                                    borderRadius: BorderRadius.circular(8)),
                                child: Icon(Icons.business, size: 40,
                                    color: Colors.grey[400])),
                          SizedBox(width: 16),
                          Expanded(child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(widget.foodBank['Name'] ?? 'Food Bank',
                                    style: TextStyle(fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF5A8F7B))),
                                SizedBox(height: 4),
                                _buildInfoRow(Icons.location_on_outlined,
                                    widget.foodBank['Location'] ?? 'N/A',
                                    iconColor: Colors.grey[600]!),
                                if (widget.foodBank['Phone'] != null &&
                                    widget.foodBank['Phone'].toString().isNotEmpty)
                                  _buildInfoRow(Icons.phone_outlined,
                                      widget.foodBank['Phone'].toString(),
                                      iconColor: Colors.grey[600]!),
                              ])),
                        ],
                      ),
                      SizedBox(height: 12),
                      if (widget.foodBank['OperatingHours'] != null &&
                          widget.foodBank['OperatingHours'].toString().isNotEmpty)
                        _buildInfoRow(Icons.access_time_outlined,
                            "Pickup Hours: ${widget.foodBank['OperatingHours']}",
                            iconColor: Colors.grey[600]!),
                      SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          if (widget.foodBank['Phone'] != null && widget.foodBank['Phone'].toString().isNotEmpty)
                            Expanded(
                              child: TextButton.icon(
                                icon: Icon(Icons.call_outlined, color: Color(0xFF5A8F7B)),
                                label: Text('Call', style: TextStyle(color: Color(0xFF5A8F7B))),
                                onPressed: _callFoodBank,
                                style: TextButton.styleFrom(padding: EdgeInsets.symmetric(horizontal: 8)),
                              ),
                            ),
                          if (widget.foodBank['Location'] != null && widget.foodBank['Location'].toString().isNotEmpty)
                            Expanded(
                              child: TextButton.icon(
                                icon: Icon(Icons.directions_outlined, color: Color(0xFF5A8F7B)),
                                label: Text('Directions', style: TextStyle(color: Color(0xFF5A8F7B))),
                                onPressed: _getDirectionsFoodBank,
                                style: TextButton.styleFrom(padding: EdgeInsets.symmetric(horizontal: 8)),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              _buildSectionTitle('Your Details for Pickup'),
              TextFormField(
                controller: _requesterNameController,
                decoration: InputDecoration(labelText: 'Full Name',
                    prefixIcon: Icon(Icons.person_outline, color: Color(0xFF5A8F7B)),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8))),
                validator: (value) => (value == null || value.isEmpty) ? 'Please enter your name' : null,
              ),
              SizedBox(height: 16),
              TextFormField(
                controller: _requesterPhoneController,
                decoration: InputDecoration(labelText: 'Phone Number',
                    prefixIcon: Icon(Icons.phone_outlined, color: Color(0xFF5A8F7B)),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8))),
                keyboardType: TextInputType.phone,
                validator: (value) => (value == null || value.isEmpty) ? 'Please enter your phone number' : null,
              ),
              SizedBox(height: 16),
              TextFormField(
                controller: _requesterEmailController,
                decoration: InputDecoration(
                    labelText: 'Email Address', // No longer "Optional"
                    prefixIcon: Icon(Icons.email_outlined, color: Color(0xFF5A8F7B)),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8))
                ),
                keyboardType: TextInputType.emailAddress,
                validator: (value) {
                  if (value == null || value.isEmpty) { // Ensures field is not empty
                    return 'Please enter your email address';
                  }
                  if (!RegExp(r"^[a-zA-Z0-9.a-zA-Z0-9.!#$%&'*+-/=?^_`{|}~]+@[a-zA-Z0-9]+\.[a-zA-Z]+").hasMatch(value)) { // Checks format only if not empty
                    return 'Please enter a valid email address';
                  }
                  return null;
                },
              ),
              SizedBox(height: 16),
              TextFormField(
                controller: _requesterAddressController,
                decoration: InputDecoration(
                  labelText: 'Your Current Address (for verification, if needed)',
                  prefixIcon: Icon(Icons.home_outlined, color: Color(0xFF5A8F7B)),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  suffixIcon: IconButton(
                    icon: _isUpdatingLocation
                        ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.0))
                        : Icon(Icons.my_location, color: Colors.green),
                    tooltip: 'Use Current Location',
                    onPressed: _updateCurrentLocation,
                  ),
                ),
                validator: (value) => (value == null || value.isEmpty) ? 'Please enter your address' : null,
                maxLines: null,
              ),
              SizedBox(height: 16),
              TextFormField(
                controller: _reasonController,
                decoration: InputDecoration(
                    labelText: 'Reason for Request (Optional)',
                    prefixIcon: Icon(Icons.help_outline, color: Color(0xFF5A8F7B)),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    hintText: "Briefly state your need, if comfortable."),
                maxLines: 3,
              ),
              SizedBox(height: 16),
              InkWell(
                onTap: () => _selectPickupDateTime(context),
                child: InputDecorator(
                  decoration: InputDecoration(
                      labelText: 'Preferred Pickup Date & Time',
                      prefixIcon: Icon(Icons.calendar_today_outlined, color: Color(0xFF5A8F7B)),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8))),
                  child: Text(_selectedPickupDateTime == null ? 'Tap to select' : DateFormat('EEE, MMM dd, yyyy  hh:mm a').format(_selectedPickupDateTime!),
                      style: TextStyle(fontSize: 16)),
                ),
              ),
              SizedBox(height: 20),

              _buildSectionTitle('Available Items to Request'),
              _isLoadingAvailableItems
                  ? Center(child: Padding(padding: const EdgeInsets.all(16.0), child: CircularProgressIndicator()))
                  : _availableItems.isEmpty
                  ? Card(
                color: Colors.yellow[50],
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: Colors.yellow[200]!)),
                child: Padding(padding: const EdgeInsets.all(16.0),
                    child: Text(
                        'No items currently listed as available for request from this food bank.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.yellow[800], fontSize: 15))),
              )
                  : ListView.builder(
                shrinkWrap: true,
                physics: NeverScrollableScrollPhysics(),
                itemCount: _availableItems.length,
                itemBuilder: (context, index) {
                  final item = _availableItems[index];
                  return _buildAvailableItemCard(item);
                },
              ),
              SizedBox(height: 30),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  icon: Icon(Icons.food_bank_outlined, color: Colors.white),
                  label: Text('Submit Food Request', style: TextStyle(fontSize: 16, color: Colors.white)),
                  onPressed: _isSubmittingRequest ? null : _submitFoodRequest,
                  style: ElevatedButton.styleFrom(
                      backgroundColor: Color(0xFF5A8F7B),
                      padding: EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      elevation: 3),
                ),
              ),
              if (_isSubmittingRequest) Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: Center(child: CircularProgressIndicator())),
              SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12.0, top: 10.0),
      child: Text(title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: Color(0xFF333333))),
    );
  }

  Widget _buildAvailableItemCard(Map<String, dynamic> item) {
    final itemId = item['available_item_id'] as int;

    double maxQuantityDouble;
    final dynamic qtyValue = item['available_quantity'];

    if (qtyValue is double) {
      maxQuantityDouble = qtyValue;
    } else if (qtyValue is int) {
      maxQuantityDouble = qtyValue.toDouble();
    } else if (qtyValue is String) {
      maxQuantityDouble = double.tryParse(qtyValue) ?? 0.0;
    } else {
      maxQuantityDouble = 0.0;
    }

    final int maxQuantity = maxQuantityDouble.floor();

    if (_quantityInputControllers[itemId] == null) {
      _quantityInputControllers[itemId] = TextEditingController(text: (_selectedQuantities[itemId] ?? 0).toString());
    } else {
      final currentControllerText = (_selectedQuantities[itemId] ?? 0).toString();
      if (_quantityInputControllers[itemId]!.text != currentControllerText) {
        final oldSelection = _quantityInputControllers[itemId]!.selection;
        _quantityInputControllers[itemId]!.text = currentControllerText;
        try {
          if (oldSelection.isValid &&
              oldSelection.start <= currentControllerText.length &&
              oldSelection.end <= currentControllerText.length) {
            _quantityInputControllers[itemId]!.selection = oldSelection;
          } else {
            _quantityInputControllers[itemId]!.selection = TextSelection.fromPosition(TextPosition(offset: currentControllerText.length));
          }
        } catch (e) {
          _quantityInputControllers[itemId]!.selection = TextSelection.fromPosition(TextPosition(offset: currentControllerText.length));
        }
      }
    }
    final currentSelectedQty = _selectedQuantities[itemId] ?? 0;
    final String? itemImageRelativePath = item['food_item_image']?.toString();
    final String? itemImageUrl = getFullImageUrl(itemImageRelativePath);

    return Dismissible(
      key: ValueKey<int>(itemId),
      direction: DismissDirection.endToStart,
      onDismissed: (direction) {
        if (mounted) {
          setState(() {
            _availableItems.removeWhere((i) => i['available_item_id'] == itemId);
            _selectedQuantities.remove(itemId);
            _quantityInputControllers[itemId]?.dispose();
            _quantityInputControllers.remove(itemId);
          });
          _showFlushbar(context, '${item['food_item_name'] ?? 'Item'} removed from request list.', Colors.green);
        }
      },
      background: Container(
        color: Colors.redAccent,
        padding: EdgeInsets.symmetric(horizontal: 20),
        alignment: AlignmentDirectional.centerEnd,
        child: Icon(Icons.delete_sweep_outlined, color: Colors.white, size: 30),
      ),
      child: Card(
        elevation: 2,
        margin: EdgeInsets.only(bottom: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Row(
            children: [
              if (itemImageUrl != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.network(
                    itemImageUrl, width: 70, height: 70, fit: BoxFit.cover,
                    errorBuilder: (c, e, s) => Container(width: 70, height: 70, decoration: BoxDecoration(color: Colors.grey[200], borderRadius: BorderRadius.circular(8)), child: Icon(Icons.image_not_supported_outlined, color: Colors.grey[400], size: 35)),
                    loadingBuilder: (context, child, loadingProgress) =>
                    (loadingProgress == null) ? child : Container(width: 70, height: 70, decoration: BoxDecoration(color: Colors.grey[200], borderRadius: BorderRadius.circular(8)), child: Center(child: CircularProgressIndicator(strokeWidth: 2.0))),
                  ),
                )
              else
                Container(width: 70, height: 70, decoration: BoxDecoration(color: Colors.grey[200], borderRadius: BorderRadius.circular(8)), child: Icon(Icons.fastfood_outlined, color: Colors.grey[400], size: 35)),
              SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item['food_item_name']?.toString() ?? 'Unknown Item', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5, color: Color(0xFF444444))),
                    SizedBox(height: 5),
                    if (item['category'] != null) Text('Category: ${item['category']}', style: TextStyle(fontSize: 13.5, color: Colors.grey[600])),
                    if (item['expiry_date'] != null && item['expiry_date'].toString().isNotEmpty)
                      Text('Expires: ${DateFormat('dd MMM yyyy').format(DateTime.parse(item['expiry_date']))}', style: TextStyle(fontSize: 13.5, color: Colors.deepOrange[600], fontWeight: FontWeight.w500)),
                    Text('Available: $maxQuantity ${item['measurement_type'] == 'Packaged' ? 'pkg' : (maxQuantity == 1 ? 'unit' : 'units')}', style: TextStyle(fontSize: 13.5, color: Colors.blueGrey[700])),
                  ],
                ),
              ),
              SizedBox(width: 10),
              if (maxQuantity > 0)
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    SizedBox(height: 30, child: IconButton(
                      icon: Icon(Icons.add_circle_outline, color: Colors.green[600], size: 22),
                      padding: EdgeInsets.zero,
                      constraints: BoxConstraints(),
                      onPressed: currentSelectedQty < maxQuantity ? () {
                        if (mounted) setState(() {
                          _selectedQuantities[itemId] = currentSelectedQty + 1;
                          _quantityInputControllers[itemId]!.text = _selectedQuantities[itemId].toString();
                          _quantityInputControllers[itemId]!.selection = TextSelection.fromPosition(TextPosition(offset: _quantityInputControllers[itemId]!.text.length));
                        });
                      } : null,
                    )),
                    Container(width: 40, height: 35, alignment: Alignment.center,
                        child: TextFormField(
                          controller: _quantityInputControllers[itemId],
                          textAlign: TextAlign.center,
                          keyboardType: TextInputType.number,
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                          decoration: InputDecoration(border: InputBorder.none, contentPadding: EdgeInsets.symmetric(vertical: 2), isDense: true),
                          onChanged: (value) {
                            int newQty = int.tryParse(value) ?? 0;
                            if (newQty < 0) newQty = 0;
                            if (newQty > maxQuantity) newQty = maxQuantity;
                            if (mounted) {
                              if (_selectedQuantities[itemId] != newQty) {
                                setState(() => _selectedQuantities[itemId] = newQty);
                              }
                              if (_quantityInputControllers[itemId]!.text != newQty.toString()) {
                                final oldSelection = _quantityInputControllers[itemId]!.selection;
                                _quantityInputControllers[itemId]!.text = newQty.toString();
                                try {
                                  if (oldSelection.isValid && oldSelection.start <= newQty.toString().length && oldSelection.end <= newQty.toString().length) {
                                    _quantityInputControllers[itemId]!.selection = oldSelection;
                                  } else {
                                    _quantityInputControllers[itemId]!.selection = TextSelection.fromPosition(TextPosition(offset: newQty.toString().length));
                                  }
                                } catch (e) {
                                  _quantityInputControllers[itemId]!.selection = TextSelection.fromPosition(TextPosition(offset: newQty.toString().length));
                                }
                              }
                            }
                          },
                        )),
                    SizedBox(height: 30, child: IconButton(
                      icon: Icon(Icons.remove_circle_outline, color: Colors.redAccent[400], size: 22),
                      padding: EdgeInsets.zero,
                      constraints: BoxConstraints(),
                      onPressed: currentSelectedQty > 0 ? () {
                        if (mounted) setState(() {
                          _selectedQuantities[itemId] = currentSelectedQty - 1;
                          _quantityInputControllers[itemId]!.text = _selectedQuantities[itemId].toString();
                          _quantityInputControllers[itemId]!.selection = TextSelection.fromPosition(TextPosition(offset: _quantityInputControllers[itemId]!.text.length));
                        });
                      } : null,
                    )),
                  ],
                )
              else
                Padding(padding: const EdgeInsets.symmetric(horizontal: 8.0),
                    child: Text("UNAVAILABLE", style: TextStyle(color: Colors.red[700], fontWeight: FontWeight.bold, fontSize: 10), textAlign: TextAlign.center)),
            ],
          ),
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
}