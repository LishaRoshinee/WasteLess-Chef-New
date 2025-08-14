// foodbank_register.dart

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import 'package:another_flushbar/flushbar.dart';

class FoodbankRegisterPage extends StatefulWidget {
  const FoodbankRegisterPage({super.key});

  @override
  State<FoodbankRegisterPage> createState() => _FoodbankRegisterPageState();
}

class _FoodbankRegisterPageState extends State<FoodbankRegisterPage> {
  final _formKey = GlobalKey<FormState>();

  final TextEditingController nameController = TextEditingController();
  final TextEditingController emailController = TextEditingController();
  final TextEditingController phoneController = TextEditingController();
  final TextEditingController locationController = TextEditingController();
  final TextEditingController capacityController = TextEditingController();
  final TextEditingController websiteController = TextEditingController();
  final TextEditingController hoursController = TextEditingController();
  final TextEditingController yearsController = TextEditingController();
  final TextEditingController descriptionController = TextEditingController();

  final List<String> _allCategories = [
    'Vegetable','Fruit','Dairy','Meat','Seafood','Grain','Beverage','Snack','Frozen Food','Canned Food',
    'Condiment','Bakery','Nuts & Seeds','Pasta & Noodles','Spices & Herbs','Other'
  ];
  final Set<String> _selectedCategories = {};

  final List<String> _capacityOptions = ['<50', '50-100', '100-200', '200-500', '>500'];
  String? _selectedCapacity;

  bool isLoading = false;
  String? _apiEndpoint;

  @override
  void initState() {
    super.initState();
    _loadApiEndpoint();
  }

  Future<dynamic> _showFlushbar(BuildContext context, String message, Color color, {Duration? duration = const Duration(seconds: 3)}) {
    if (!mounted) return Future.value();
    return Flushbar(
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

  Future<void> _loadApiEndpoint() async {
    await dotenv.load(fileName: ".env");
    String? env = dotenv.env['ENVIRONMENT'];
    String? serverIp = env == 'dev' ? dotenv.env['DB_HOST_EMU'] : dotenv.env['DB_HOST_IP'];

    setState(() {
      _apiEndpoint = 'http://$serverIp/waste_less_chef/register_foodbank.php';
    });
  }

  // --- MODIFIED FUNCTION ---
  void registerFoodbank() async {
    if (_formKey.currentState!.validate() && _selectedCapacity != null && _apiEndpoint != null) {
      setState(() => isLoading = true);

      // --- Geocoding Logic Added Here ---
      double? latitude;
      double? longitude;

      try {
        List<Location> locations = await locationFromAddress(locationController.text);
        if (locations.isNotEmpty) {
          latitude = locations.first.latitude;
          longitude = locations.first.longitude;
        } else {
          if (mounted) _showFlushbar(context, "Could not find coordinates for the address. Please check the address.", Colors.redAccent);
          setState(() => isLoading = false);
          return; // Stop the process if geocoding fails
        }
      } catch (e) {
        if (mounted) _showFlushbar(context, "Geocoding error: Please enter a valid address.", Colors.redAccent);
        setState(() => isLoading = false);
        return; // Stop the process on error
      }
      // --- End of Geocoding Logic ---

      final String selectedCategories = _selectedCategories.join(',');
      final String selectedCapacity = _selectedCapacity!;

      // --- Updated requestData with latitude and longitude ---
      final Map<String, dynamic> requestData = {
        "name": nameController.text,
        "email": emailController.text,
        "phone": phoneController.text,
        "location": locationController.text,
        "latitude": latitude,         // ADDED
        "longitude": longitude,       // ADDED
        "categories": selectedCategories,
        "capacity": selectedCapacity,
        "website": websiteController.text,
        "hours": hoursController.text,
        "years": int.tryParse(yearsController.text) ?? 0,
        "description": descriptionController.text,
      };

      try {
        final response = await http.post(
          Uri.parse(_apiEndpoint!),
          headers: {"Content-Type": "application/json"},
          body: json.encode(requestData),
        );

        if (!mounted) return;

        final data = json.decode(response.body);
        if (data["status"] == "success") {
          await _showFlushbar(context, "Registration submitted. Awaiting admin approval.", Colors.green);
          if (mounted) {
            Navigator.pop(context);
          }
        } else {
          _showFlushbar(context, "Error: ${data['message']}", Colors.redAccent);
        }
      } catch (e) {
        if (!mounted) return;
        _showFlushbar(context, "Failed to register: $e", Colors.redAccent);
      }

      if (mounted) {
        setState(() => isLoading = false);
      }
    } else {
      if (_selectedCapacity == null && mounted) {
        _showFlushbar(context, "Please select a capacity.", Colors.redAccent);
      }
    }
  }

  Future<void> _getCurrentLocation() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      if (!mounted) return;
      _showFlushbar(context, "Location services are disabled.", Colors.redAccent);
      return;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        if (!mounted) return;
        _showFlushbar(context, "Location permission denied.", Colors.redAccent);
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      if (!mounted) return;
      _showFlushbar(context, "Location permission permanently denied.", Colors.redAccent);
      return;
    }

    // Show a loading indicator
    _showFlushbar(context, "Fetching current location...", Colors.blue, duration: null);

    Position position = await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    );

    // Dismiss the loading indicator
    if (mounted) Navigator.of(context).pop();

    List<Placemark> placemarks = await placemarkFromCoordinates(
      position.latitude,
      position.longitude,
    );

    String fullAddress = placemarks.isNotEmpty
        ? [
      placemarks[0].street,
      placemarks[0].subLocality,
      placemarks[0].locality,
      placemarks[0].administrativeArea,
      placemarks[0].country,
      placemarks[0].postalCode
    ].whereType<String>().where((e) => e.isNotEmpty).join(", ")
        : "Unable to fetch location.";

    if (!mounted) return;
    setState(() {
      locationController.text = fullAddress;
    });
  }


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text("Foodbank Registration"),
        backgroundColor: const Color(0xFF5A8F7B),
        foregroundColor: Colors.white,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              children: [
                _buildTextField(nameController, "Name"),
                _buildTextField(emailController, "Email", keyboard: TextInputType.emailAddress),
                _buildTextField(phoneController, "Phone", keyboard: TextInputType.phone),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: TextFormField(
                    controller: locationController,
                    decoration: InputDecoration(
                      labelText: "Location",
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.location_on),
                        onPressed: _getCurrentLocation,
                      ),
                    ),
                    validator: (value) => value == null || value.isEmpty ? "Required field" : null,
                  ),
                ),
                _buildTextField(websiteController, "Website / Social Media"),
                _buildTextField(hoursController, "Operating Hours (e.g. 9am - 5pm)"),
                _buildTextField(yearsController, "Years in Operation", keyboard: TextInputType.number),
                _buildTextField(descriptionController, "Brief Description / Mission", maxLines: 3),
                const SizedBox(height: 16),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text("Accepted Categories",
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                ),
                Wrap(
                  spacing: 8,
                  children: _allCategories.map((category) {
                    final isSelected = _selectedCategories.contains(category);
                    return FilterChip(
                      label: Text(category),
                      selected: isSelected,
                      selectedColor: const Color(0xFF5A8F7B),
                      checkmarkColor: Colors.white,
                      labelStyle: TextStyle(color: isSelected ? Colors.white : Colors.black),
                      onSelected: (bool selected) {
                        setState(() {
                          if (selected) {
                            _selectedCategories.add(category);
                          } else {
                            _selectedCategories.remove(category);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text("Capacity (kg)", style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                ),
                Wrap(
                  spacing: 10,
                  children: _capacityOptions.map((option) {
                    final isSelected = _selectedCapacity == option;
                    return ChoiceChip(
                      label: Text(option),
                      selected: isSelected,
                      selectedColor: const Color(0xFF5A8F7B),
                      labelStyle: TextStyle(color: isSelected ? Colors.white : Colors.black),
                      onSelected: (selected) {
                        setState(() {
                          _selectedCapacity = selected ? option : null;
                        });
                      },
                    );
                  }).toList(),
                ),
                if (_selectedCapacity == null)
                  const Padding(
                    padding: EdgeInsets.only(top: 8.0),
                    child: Text("Please select a capacity.", style: TextStyle(color: Colors.red)),
                  ),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: isLoading ? null : registerFoodbank,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF5A8F7B),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: isLoading
                      ? const CircularProgressIndicator(color: Colors.white)
                      : const Text("Submit", style: TextStyle(fontSize: 18)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTextField(TextEditingController controller, String label,
      {TextInputType keyboard = TextInputType.text, bool isPassword = false, int maxLines = 1}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: TextFormField(
        controller: controller,
        obscureText: isPassword,
        keyboardType: keyboard,
        maxLines: maxLines,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        validator: (value) => value == null || value.isEmpty ? "Required field" : null,
      ),
    );
  }
}