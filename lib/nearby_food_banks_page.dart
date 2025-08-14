import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:waste_less_chef/home.dart'; // Your home screen import

// FoodBank Model (can be in a separate models file if preferred)
class FoodBank {
  final int foodBankID;
  final String name;
  final String? email;
  final String? phone;
  final String location; // Address string
  final String? foodbankImage;
  final String? acceptedFoodCategories;
  final String? capacity;
  final String? websiteLink;
  final String? operatingHours;
  final int? yearsInOperation;
  final String? description;
  final String status;
  final double? latitude;
  final double? longitude;

  FoodBank({
    required this.foodBankID,
    required this.name,
    this.email,
    this.phone,
    required this.location,
    this.foodbankImage,
    this.acceptedFoodCategories,
    this.capacity,
    this.websiteLink,
    this.operatingHours,
    this.yearsInOperation,
    this.description,
    required this.status,
    this.latitude,
    this.longitude,
  });

  factory FoodBank.fromJson(Map<String, dynamic> json) {
    return FoodBank(
      foodBankID: int.parse(json['FoodBankID'].toString()),
      name: json['Name'] ?? 'N/A',
      email: json['Email'],
      phone: json['Phone'],
      location: json['Location'] ?? 'N/A',
      foodbankImage: json['FoodbankImage'],
      acceptedFoodCategories: json['AcceptedFoodCategories'],
      capacity: json['Capacity'],
      websiteLink: json['WebsiteLink'],
      operatingHours: json['OperatingHours'],
      yearsInOperation: json['YearsInOperation'] != null ? int.tryParse(json['YearsInOperation'].toString()) : null,
      description: json['Description'],
      status: json['Status'] ?? 'Unknown',
      latitude: json['Latitude'] != null ? double.tryParse(json['Latitude'].toString()) : null,
      longitude: json['Longitude'] != null ? double.tryParse(json['Longitude'].toString()) : null,
    );
  }
}


class NearbyFoodBanksPage extends StatefulWidget {
  static const routeName = '/nearby-food-banks';

  // If you have global config for URLs, you might not need to pass them.
  // Otherwise, consider passing them:
  // final String serverBaseUrl;
  // final String appBaseImageUrl;

  const NearbyFoodBanksPage({
    super.key,
    // required this.serverBaseUrl,
    // required this.appBaseImageUrl,
  });

  @override
  State<NearbyFoodBanksPage> createState() => _NearbyFoodBanksPageState();
}

class _NearbyFoodBanksPageState extends State<NearbyFoodBanksPage> {
  GoogleMapController? _mapController;
  final Set<Marker> _markers = {};
  List<FoodBank> _foodBanks = [];
  bool _isLoading = true;
  String? _errorMessage;
  // FoodBank? _selectedFoodBank; // Not strictly needed if modal shows details directly

  String _googleApiKey = '';
  // IMPORTANT: Configure these URLs for your environment
  // These can be loaded from .env or passed as widget parameters
  String _serverBaseUrl = '';
  String _appBaseImageUrl = '';

  // Default camera position (e.g., Kuala Lumpur or a sensible default for your app)
  static const LatLng _defaultCenter = LatLng(3.1390, 101.6869);

  @override
  void initState() {
    super.initState();
    _loadConfigAndFetchData();
  }

  Future<void> _loadConfigAndFetchData() async {
    await _loadEnv();
    if (_googleApiKey.isNotEmpty && _serverBaseUrl.isNotEmpty) {
      await _fetchFoodBanks();
    } else {
      setState(() {
        _isLoading = false;
        // Error message for missing config is handled in _loadEnv or build method
      });
    }
  }

  Future<void> _loadEnv() async {
    try {
      if (!dotenv.isInitialized) {
        await dotenv.load(fileName: ".env");
      }
      if (mounted) {
        _googleApiKey = dotenv.env['GOOGLE_MAPS_API_KEY'] ?? '';

        // *** Replace with your actual URLs or load from .env ***
        // Example: _serverBaseUrl = dotenv.env['SERVER_API_URL'] ?? 'http://192.168.0.145/waste_less_chef_api/';
        // Example: _appBaseImageUrl = dotenv.env['SERVER_IMAGE_URL'] ?? 'http://192.168.0.145/waste_less_chef_api/uploads/';

        // Using your DB_HOST_IP as a base for example. Adjust path as needed.
        _serverBaseUrl = 'http://${dotenv.env['DB_HOST_IP'] ?? 'localhost'}/waste_less_chef/';
        _appBaseImageUrl = 'http://${dotenv.env['DB_HOST_IP'] ?? 'localhost'}/waste_less_chef/'; // Assuming 'uploads' for images

        if (_googleApiKey.isEmpty) {
          _errorMessage = (_errorMessage ?? "") + " Google Maps API Key not found.";
        }
        if (_serverBaseUrl.isEmpty || _serverBaseUrl == 'http://localhost/waste_less_chef_api/') { // Check if it's still default/empty
          _errorMessage = (_errorMessage ?? "") + " Server base URL not configured properly.";
        }
      }
    } catch (e) {
      print("Error loading .env: $e");
      if (mounted) {
        _errorMessage = "Error loading app configuration.";
      }
    }
    // No need to call setState here if _loadConfigAndFetchData handles it
  }

  Future<void> _fetchFoodBanks() async {
    if (_serverBaseUrl.isEmpty) {
      setState(() {
        _isLoading = false;
        _errorMessage = _errorMessage ?? "Server URL not set. Cannot fetch food banks.";
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final Uri apiUrl = Uri.parse('${_serverBaseUrl}foodbank/get_approved_foodbanks.php');
      final response = await http.get(apiUrl).timeout(const Duration(seconds: 20));

      if (!mounted) return;

      if (response.statusCode == 200) {
        final responseBody = response.body;
        if (responseBody.trim().startsWith('<')) { // Check for HTML error response
          print("HTML error from get_approved_foodbanks: $responseBody");
          setState(() {
            _errorMessage = "Failed to load food banks: Server returned an unexpected response.";
            _isLoading = false;
          });
          return;
        }
        final data = json.decode(responseBody);
        if (data['success'] == true && data['foodbanks'] != null) {
          List<FoodBank> loadedFoodBanks = (data['foodbanks'] as List)
              .map((fbJson) => FoodBank.fromJson(fbJson))
              .where((fb) => fb.latitude != null && fb.longitude != null)
              .toList();
          setState(() {
            _foodBanks = loadedFoodBanks;
            _updateMarkers();
            _isLoading = false;
            if (_foodBanks.isEmpty) {
              _errorMessage = "No approved food banks found with location data.";
            }
          });
        } else {
          setState(() {
            _errorMessage = data['message'] ?? "Failed to load food banks.";
            _isLoading = false;
          });
        }
      } else {
        setState(() {
          _errorMessage = "Error fetching food banks: ${response.statusCode}.";
          _isLoading = false;
        });
      }
    } catch (e) {
      print("Exception fetching food banks: $e");
      if (mounted) {
        setState(() {
          _errorMessage = "An error occurred while fetching data: $e";
          _isLoading = false;
        });
      }
    }
  }

  void _updateMarkers() {
    if (!mounted) return;
    _markers.clear();
    for (var foodBank in _foodBanks) {
      if (foodBank.latitude != null && foodBank.longitude != null) {
        _markers.add(
          Marker(
            markerId: MarkerId(foodBank.foodBankID.toString()),
            position: LatLng(foodBank.latitude!, foodBank.longitude!),
            infoWindow: InfoWindow(
              title: foodBank.name,
              snippet: foodBank.location.length > 30 ? '${foodBank.location.substring(0, 30)}...' : foodBank.location,
            ),
            onTap: () {
              _showFoodBankDetailsModal(foodBank);
            },
          ),
        );
      }
    }
    if (_mapController != null) {
      _fitAllMarkers();
    }
  }

  void _fitAllMarkers() {
    if (_markers.isEmpty || _mapController == null) {
      if (_mapController != null) { // If no markers, zoom to default or user location
        _mapController!.animateCamera(CameraUpdate.newLatLngZoom(_defaultCenter, 10));
      }
      return;
    }

    if (_markers.length == 1) {
      _mapController!.animateCamera(CameraUpdate.newLatLngZoom(_markers.first.position, 14.0));
      return;
    }

    double minLat = _markers.first.position.latitude;
    double maxLat = _markers.first.position.latitude;
    double minLng = _markers.first.position.longitude;
    double maxLng = _markers.first.position.longitude;

    for (Marker marker in _markers) {
      minLat = marker.position.latitude < minLat ? marker.position.latitude : minLat;
      maxLat = marker.position.latitude > maxLat ? marker.position.latitude : maxLat;
      minLng = marker.position.longitude < minLng ? marker.position.longitude : minLng;
      maxLng = marker.position.longitude > maxLng ? marker.position.longitude : maxLng;
    }

    // Add a small padding if min and max are the same (e.g. all markers at same point)
    if (minLat == maxLat) {
      minLat -= 0.001;
      maxLat += 0.001;
    }
    if (minLng == maxLng) {
      minLng -= 0.001;
      maxLng += 0.001;
    }

    _mapController!.animateCamera(CameraUpdate.newLatLngBounds(
      LatLngBounds(
        southwest: LatLng(minLat, minLng),
        northeast: LatLng(maxLat, maxLng),
      ),
      50.0, // Padding
    ));
  }

  void _onMapCreated(GoogleMapController controller) {
    _mapController = controller;
    if (_markers.isNotEmpty) {
      _fitAllMarkers();
    } else if (_foodBanks.isEmpty && !_isLoading) { // No foodbanks loaded yet, zoom to default
      _mapController!.animateCamera(CameraUpdate.newLatLngZoom(_defaultCenter, 10));
    }
  }

  String? _getFullImageUrl(String? relativePath) {
    if (_appBaseImageUrl.isNotEmpty && relativePath != null && relativePath.isNotEmpty) {
      String baseUrl = _appBaseImageUrl;
      if (!baseUrl.endsWith('/')) {
        baseUrl += '/';
      }
      String imagePath = relativePath;
      if (imagePath.startsWith('/')) {
        imagePath = imagePath.substring(1);
      }
      // Check if relativePath is already a full URL
      if (Uri.tryParse(relativePath)?.isAbsolute ?? false) {
        return relativePath;
      }
      return baseUrl + imagePath;
    }
    return null;
  }

  void _showFoodBankDetailsModal(FoodBank foodBank) {
    final imageUrl = _getFullImageUrl(foodBank.foodbankImage);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent, // For custom shape
      builder: (BuildContext context) {
        return DraggableScrollableSheet(
          initialChildSize: 0.5,
          minChildSize: 0.3,
          maxChildSize: 0.85,
          expand: false,
          builder: (_, scrollController) {
            return Container(
              decoration: BoxDecoration(
                color: Theme.of(context).canvasColor, // Or Colors.white
                borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.1),
                    blurRadius: 10,
                    spreadRadius: 5,
                  ),
                ],
              ),
              child: Column(
                children: [
                  // Drag Handle
                  Container(
                    width: 40,
                    height: 5,
                    margin: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.grey[300],
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      controller: scrollController,
                      padding: const EdgeInsets.only(left: 16.0, right: 16.0, bottom: 16.0),
                      children: <Widget>[
                        if (imageUrl != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16.0),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12.0),
                              child: Image.network(
                                imageUrl,
                                height: 180,
                                width: double.infinity,
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) => Container(
                                  height: 180,
                                  color: Colors.grey[200],
                                  child: Icon(Icons.business, size: 60, color: Colors.grey[400]),
                                ),
                              ),
                            ),
                          ),
                        Text(
                          foodBank.name,
                          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        _buildDetailRow(Icons.location_on_outlined, "Address", foodBank.location),
                        if (foodBank.phone != null && foodBank.phone!.isNotEmpty)
                          _buildDetailRowWithAction(Icons.phone_outlined, "Phone", foodBank.phone!, () async {
                            final Uri telUri = Uri(scheme: 'tel', path: foodBank.phone!);
                            if (await canLaunchUrl(telUri)) {
                              await launchUrl(telUri);
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Could not call ${foodBank.phone!}')),
                              );
                            }
                          }, "Call"),
                        if (foodBank.email != null && foodBank.email!.isNotEmpty)
                          _buildDetailRowWithAction(Icons.email_outlined, "Email", foodBank.email!, () async {
                            final Uri emailUri = Uri(scheme: 'mailto', path: foodBank.email!);
                            if (await canLaunchUrl(emailUri)) {
                              await launchUrl(emailUri);
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Could not email ${foodBank.email!}')),
                              );
                            }
                          }, "Email"),
                        if (foodBank.operatingHours != null && foodBank.operatingHours!.isNotEmpty)
                          _buildDetailRow(Icons.access_time_outlined, "Operating Hours", foodBank.operatingHours!),
                        if (foodBank.acceptedFoodCategories != null && foodBank.acceptedFoodCategories!.isNotEmpty)
                          _buildDetailRow(Icons.fastfood_outlined, "Accepts", foodBank.acceptedFoodCategories!),
                        if (foodBank.websiteLink != null && foodBank.websiteLink!.isNotEmpty)
                          _buildDetailRowWithAction(Icons.language_outlined, "Website", foodBank.websiteLink!, () async {
                            // Ensures the URL has a scheme (http or https)
                            final Uri url = Uri.parse(foodBank.websiteLink!.startsWith('http') ? foodBank.websiteLink! : 'https://${foodBank.websiteLink!}');

                            if (await canLaunchUrl(url)) {
                              // This line opens the URL in an external browser
                              await launchUrl(url, mode: LaunchMode.externalApplication);
                            } else {
                              if (mounted) { // Check if the widget is still in the tree
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Could not launch ${foodBank.websiteLink!}')),
                                );
                              }
                            }
                          }, "Visit"),
                        if (foodBank.description != null && foodBank.description!.isNotEmpty)
                          _buildDetailRow(Icons.info_outline, "About", foodBank.description!),
                        const SizedBox(height: 20), // Space at the bottom
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildDetailRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: Theme.of(context).primaryColor, size: 22),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.grey[600])),
                const SizedBox(height: 3),
                Text(value, style: const TextStyle(fontSize: 15)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRowWithAction(IconData icon, String label, String value, VoidCallback onPressed, String actionText) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: Theme.of(context).primaryColor, size: 22),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.grey[600])),
                const SizedBox(height: 3),
                Text(value, style: const TextStyle(fontSize: 15)),
              ],
            ),
          ),
          TextButton(
            onPressed: onPressed,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(actionText, style: TextStyle(color: Theme.of(context).primaryColor, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Nearby Food Banks'),
        backgroundColor: const Color(0xFF5A8F7B),
        foregroundColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (Navigator.canPop(context)) {
              Navigator.pop(context);
            } else {
              // Fallback if it cannot pop (e.g., it's the first screen)
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (context) => const HomeScreen()),
              );
            }
          },
        ),
      ),
      body: Stack(
        children: [
          if (_googleApiKey.isEmpty && !_isLoading)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(20.0),
                child: Text(
                  _errorMessage ?? "Google Maps API Key is missing or app configuration failed. Map functionality is disabled.",
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.red, fontSize: 16, fontWeight: FontWeight.w500),
                ),
              ),
            )
          else
            GoogleMap(
              onMapCreated: _onMapCreated,
              initialCameraPosition: CameraPosition(
                target: _defaultCenter,
                zoom: 10.0,
              ),
              markers: _markers,
              myLocationEnabled: true,
              myLocationButtonEnabled: true,
              zoomControlsEnabled: true,
              mapToolbarEnabled: false, // Hides the "open in google maps" buttons on marker tap
              gestureRecognizers: const {}, // Fixes potential issues with gestures on some devices
            ),
          if (_isLoading)
            const Center(child: CircularProgressIndicator(valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF5A8F7B)))),
          if (!_isLoading && _errorMessage != null && _googleApiKey.isNotEmpty)
            Positioned( // Show error message as an overlay banner if map is potentially active
              top: 0,
              left: 0,
              right: 0,
              child: Container(
                color: Colors.redAccent.withOpacity(0.9),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Text(
                  _errorMessage!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                ),
              ),
            ),
        ],
      ),
    );
  }
}