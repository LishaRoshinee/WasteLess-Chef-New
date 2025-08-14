//rider_profile.dart
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import 'package:waste_less_chef/login.dart'; // Assuming LoginPage is here
import 'package:waste_less_chef/rider/rider_session_manager.dart';
import 'package:another_flushbar/flushbar.dart'; // Import for Flushbar

class RiderProfileScreen extends StatefulWidget {
  const RiderProfileScreen({super.key});

  @override
  _RiderProfileScreenState createState() => _RiderProfileScreenState();
}

class _RiderProfileScreenState extends State<RiderProfileScreen> {
  late TextEditingController _nameController;
  late TextEditingController _emailController;
  late TextEditingController _phoneController;
  late TextEditingController _locationController;
  late TextEditingController _vehicleNumberPlateController; // Will be used for display only
  late TextEditingController _nricController;

  File? _profileImageFile;
  String? _profileImageApiUrl;
  String? _initialProfileImageRelativePath;

  String? _selectedVehicleType; // This will now be used for display only

  bool _isLoading = false; // For update operation
  bool _isFetching = true; // For initial data fetch

  String _baseApiUrl = '';
  String _initializationError = ''; // To store errors from initState

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
    _emailController = TextEditingController();
    _phoneController = TextEditingController();
    _locationController = TextEditingController();
    _vehicleNumberPlateController = TextEditingController(); // Initialize for display
    _nricController = TextEditingController();
    _initializeScreen();
  }

  // ADDED NEW FLUSHBAR FUNCTION
  void _showFlushbar(BuildContext context, String message, Color color, {Duration? duration = const Duration(seconds: 3)}) {
    if (!Navigator.of(context).mounted) return;

    Flushbar(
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

  Future<void> _initializeScreen() async {
    if (!mounted) return;
    setState(() {
      _isFetching = true;
      _initializationError = '';
    });

    bool envLoaded = await _loadEnvVariables();
    if (!envLoaded) {
      if (mounted) {
        setState(() {
          _isFetching = false;
        });
      }
      return;
    }

    if (_baseApiUrl.isEmpty) {
      if (mounted) {
        setState(() {
          _initializationError = 'Critical Error: API Base URL not set after environment load.';
          _isFetching = false;
        });
      }
      return;
    }

    await _fetchRiderProfile();
  }

  Future<bool> _loadEnvVariables() async {
    if (!mounted) return false;

    try {
      await dotenv.load(fileName: ".env");

      if (!dotenv.isInitialized) {
        print("RiderProfileScreen: Dotenv failed to initialize after load attempt.");
        if (mounted) {
          _initializationError = 'Error: Environment configuration failed (dotenv not initialized).';
        }
        return false;
      }

      final env = dotenv.env['ENVIRONMENT'];
      final serverIp = env == 'dev'
          ? dotenv.env['DB_HOST_EMU']
          : dotenv.env['DB_HOST_IP'];

      if (serverIp != null && serverIp.isNotEmpty) {
        _baseApiUrl = 'http://$serverIp/waste_less_chef';
        print("RiderProfileScreen: Base API URL set to: $_baseApiUrl");
        return true;
      } else {
        print("RiderProfileScreen: Server IP for API is not configured (DB_HOST_IP or DB_HOST_EMU not found in .env).");
        if (mounted) {
          _initializationError = 'Error: API server configuration is missing (DB_HOST_IP or DB_HOST_EMU not found in .env).';
        }
        return false;
      }
    } catch (e) {
      print("RiderProfileScreen: .env load error $e");
      if (mounted) {
        _initializationError = 'Error loading environment: $e';
      }
      return false;
    }
  }

  Future<void> _fetchRiderProfile() async {
    if (!mounted) return;
    if (!_isFetching) {
      setState(() => _isFetching = true);
    }

    final riderId = await RiderSessionManager.getRiderId();
    if (riderId == null) {
      if (mounted) {
        setState(() {
          _initializationError = 'Error: Rider ID not found. Please login again.';
          _isFetching = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            Navigator.pushAndRemoveUntil(
              context,
              MaterialPageRoute(builder: (context) => const LoginPage()),
                  (Route<dynamic> route) => false,
            );
          }
        });
      }
      return;
    }

    if (_baseApiUrl.isEmpty) {
      if (mounted) {
        setState(() {
          _initializationError = 'API URL not configured (baseApiUrl is empty). Cannot fetch profile.';
          _isFetching = false;
        });
      }
      return;
    }

    try {
      String uri = "$_baseApiUrl/rider/get_rider_profile.php";
      print("Attempting to fetch from: $uri");
      var response = await http.post(
        Uri.parse(uri),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({"rider_id": riderId.toString()}),
      ).timeout(const Duration(seconds: 15));

      if (mounted) {
        if (response.statusCode == 200) {
          var data = jsonDecode(response.body);
          if (data['success']) {
            setState(() {
              _nameController.text = data['name'] ?? '';
              _emailController.text = data['email'] ?? '';
              _phoneController.text = data['phone'] ?? '';
              _locationController.text = data['location'] ?? '';
              _selectedVehicleType = data['vehicle_type']?.isNotEmpty == true ? data['vehicle_type'] : null;
              _vehicleNumberPlateController.text = data['vehicle_number_plate'] ?? ''; // Fetch Vehicle Plate
              _nricController.text = data['nric'] ?? '';

              _initialProfileImageRelativePath = data['profile_picture'];
              if (_initialProfileImageRelativePath != null && _initialProfileImageRelativePath!.isNotEmpty) {
                String pathSegment = _initialProfileImageRelativePath!.startsWith('/')
                    ? _initialProfileImageRelativePath!.substring(1)
                    : _initialProfileImageRelativePath!;
                _profileImageApiUrl = "$_baseApiUrl/$pathSegment";
              } else {
                _profileImageApiUrl = null;
              }
              _initializationError = '';
            });
          } else {
            if (mounted) {
              _showFlushbar(context, data['message'] ?? 'Failed to fetch rider profile', Colors.redAccent);
              setState(() {
                _initializationError = data['message'] ?? 'Failed to fetch rider profile';
              });
            }
          }
        } else {
          if (mounted) {
            final String errorMessage = 'Server error: ${response.statusCode}. Response: ${response.body.length > 100 ? response.body.substring(0,100) : response.body }...';
            _showFlushbar(context, errorMessage, Colors.redAccent);
            setState(() {
              _initializationError = 'Server error: ${response.statusCode}. Check server logs and ensure PHP script is reachable.';
            });
          }
        }
      }
    } catch (e) {
      if (mounted) {
        _showFlushbar(context, 'Error fetching profile: $e', Colors.redAccent);
        setState(() {
          _initializationError = 'Error fetching profile: $e. Check connection and server.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isFetching = false);
      }
    }
  }

  Future<void> _getCurrentLocation() async {
    bool serviceEnabled;
    LocationPermission permission;

    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      if (mounted) {
        _showFlushbar(context, 'Location services are disabled.', Colors.redAccent);
      }
      return;
    }

    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        if (mounted) {
          _showFlushbar(context, 'Location permission denied.', Colors.redAccent);
        }
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      if (mounted) {
        _showFlushbar(context, 'Location permissions are permanently denied. Please enable them in settings.', Colors.redAccent);
      }
      return;
    }

    try {
      final position = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high);
      final placemarks = await placemarkFromCoordinates(
          position.latitude, position.longitude);

      if (mounted && placemarks.isNotEmpty) {
        final Placemark place = placemarks[0];
        final street = place.street ?? '';
        final subLocality = place.subLocality ?? '';
        final locality = place.locality ?? '';
        final administrativeArea = place.administrativeArea ?? '';
        final postalCode = place.postalCode ?? '';
        final country = place.country ?? '';

        final addressParts = [street, subLocality, locality, administrativeArea, postalCode, country]
            .where((part) => part.isNotEmpty)
            .toList();
        final address = addressParts.join(', ');

        setState(() {
          _locationController.text = address;
        });
      }
    } catch (e) {
      if(mounted) {
        _showFlushbar(context, 'Failed to get location: $e', Colors.redAccent);
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _locationController.dispose();
    _vehicleNumberPlateController.dispose();
    _nricController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(source: ImageSource.gallery, imageQuality: 70, maxWidth: 800);

    if (pickedFile != null) {
      setState(() {
        _profileImageFile = File(pickedFile.path);
        _profileImageApiUrl = null;
      });
    }
  }

  Future<void> _updateRiderProfile() async {
    if (!mounted) return;
    setState(() => _isLoading = true);

    final riderId = await RiderSessionManager.getRiderId();
    if (riderId == null) {
      if (mounted) {
        _showFlushbar(context, 'Error: Rider ID not found. Cannot update.', Colors.redAccent);
        setState(() => _isLoading = false);
      }
      return;
    }

    if (_baseApiUrl.isEmpty) {
      if (mounted) {
        _showFlushbar(context, 'API URL not configured. Cannot update profile.', Colors.redAccent);
        setState(() => _isLoading = false);
      }
      return;
    }

    try {
      String uri = "$_baseApiUrl/rider/update_rider_profile.php";
      var request = http.MultipartRequest('POST', Uri.parse(uri));

      request.fields['rider_id'] = riderId.toString();
      request.fields['name'] = _nameController.text;
      request.fields['email'] = _emailController.text;
      request.fields['phone'] = _phoneController.text;
      request.fields['location'] = _locationController.text;
      // DO NOT SEND vehicle_type as it's non-editable
      // DO NOT SEND vehicle_number_plate as it's non-editable
      // NRIC is also non-editable, so not sent

      if (_profileImageFile != null) {
        request.files.add(
          await http.MultipartFile.fromPath(
            'rider_image',
            _profileImageFile!.path,
          ),
        );
      }

      var response = await request.send();
      var responseData = await response.stream.bytesToString();
      var jsonResponse = jsonDecode(responseData);

      if (mounted) {
        if (response.statusCode == 200 && jsonResponse['success']) {
          String? newRelativeImagePath = jsonResponse['profile_image_path'];

          setState(() {
            if (newRelativeImagePath != null && newRelativeImagePath.isNotEmpty) {
              _initialProfileImageRelativePath = newRelativeImagePath;
              String pathSegment = newRelativeImagePath.startsWith('/')
                  ? newRelativeImagePath.substring(1)
                  : newRelativeImagePath;
              _profileImageApiUrl = "$_baseApiUrl/$pathSegment";
            } else {
              if (jsonResponse.containsKey('profile_image_path')) {
                _profileImageApiUrl = null;
                _initialProfileImageRelativePath = null;
              }
            }
            _profileImageFile = null;
          });

          _showFlushbar(context, 'Profile updated successfully', Colors.green);
        } else {
          _showFlushbar(context, jsonResponse['message'] ?? 'Failed to update profile. Status: ${response.statusCode}', Colors.redAccent);
        }
      }
    } catch (e) {
      if (mounted) {
        _showFlushbar(context, 'Error updating profile: $e', Colors.redAccent);
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    ImageProvider? currentImageProvider;
    if (_profileImageFile != null) {
      currentImageProvider = FileImage(_profileImageFile!);
    } else if (_profileImageApiUrl != null && _profileImageApiUrl!.isNotEmpty) {
      currentImageProvider = NetworkImage(_profileImageApiUrl!);
    } else {
      currentImageProvider = const AssetImage('images/rider_profile.jpg');
    }


    if (_isFetching) {
      return Scaffold(
        backgroundColor: Colors.grey[100],
        body: Center(child: CircularProgressIndicator(color: theme.primaryColor)),
      );
    }

    if (_initializationError.isNotEmpty && _nameController.text.isEmpty) {
      return Scaffold(
        backgroundColor: Colors.grey[100],
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.error_outline, color: Colors.red, size: 50),
                const SizedBox(height: 10),
                Text(
                  _initializationError,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.red, fontSize: 16),
                ),
                const SizedBox(height: 20),
                ElevatedButton(
                  onPressed: _initializeScreen,
                  child: const Text('Try Again'),
                )
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.grey[100],
      body: RefreshIndicator(
        onRefresh: _fetchRiderProfile,
        color: theme.primaryColor,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          child: _isLoading
              ? Center(child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 50.0),
            child: CircularProgressIndicator(color: theme.primaryColor),
          ))
              : Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              GestureDetector(
                onTap: _pickImage,
                child: CircleAvatar(
                  radius: 60,
                  backgroundColor: theme.colorScheme.primaryContainer.withOpacity(0.3),
                  backgroundImage: currentImageProvider,
                  onBackgroundImageError: (exception, stackTrace) {
                    print("Error loading profile image: $exception for URL: $_profileImageApiUrl");
                    if (mounted && currentImageProvider is NetworkImage) {
                      setState(() {
                        _profileImageApiUrl = null;
                      });
                    }
                  },
                  child: (currentImageProvider is AssetImage || (_profileImageFile == null && (_profileImageApiUrl == null || _profileImageApiUrl!.isEmpty)))
                      ? Icon(Icons.camera_alt, size: 30, color: Colors.grey[700])
                      : null,
                ),
              ),
              const SizedBox(height: 10),
              TextButton.icon(
                onPressed: _pickImage,
                icon: Icon(Icons.edit, size: 16, color: theme.primaryColor),
                label: Text("Change Photo", style: TextStyle(color: theme.primaryColor)),
              ),
              const SizedBox(height: 10),

              _buildEditableInfoTile(Icons.person_outline, "Name", _nameController, theme),
              _buildEditableInfoTile(Icons.email_outlined, "Email", _emailController, theme, inputType: TextInputType.emailAddress),
              _buildEditableInfoTile(Icons.phone_outlined, "Phone", _phoneController, theme, inputType: TextInputType.phone),
              _buildEditableLocationTile(Icons.location_on_outlined, "Location", _locationController, theme),

              _buildDisplayInfoTile(Icons.directions_car_filled_outlined, "Vehicle Type", _selectedVehicleType, theme),
              _buildDisplayInfoTile(Icons.perm_identity_outlined, "NRIC", _nricController.text.isNotEmpty ? _nricController.text : null, theme),

              // Display Vehicle Plate (read-only) using the controller that holds its value
              _buildDisplayInfoTile(Icons.badge_outlined, "Vehicle Plate", _vehicleNumberPlateController.text.isNotEmpty ? _vehicleNumberPlateController.text : null, theme),


              const SizedBox(height: 30),
              ElevatedButton.icon(
                onPressed: _isLoading ? null : _updateRiderProfile,
                icon: const Icon(Icons.save_alt_outlined, color: Colors.white),
                label: const Text("Save Changes", style: TextStyle(color: Colors.white)),
                style: ElevatedButton.styleFrom(
                    backgroundColor: theme.primaryColor,
                    padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 15),
                    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEditableInfoTile(IconData icon, String title, TextEditingController controller, ThemeData theme, {TextInputType inputType = TextInputType.text}) {
    return Card(
      elevation: 1.5,
      margin: const EdgeInsets.symmetric(vertical: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.only(left: 16.0, right: 8.0, top: 4.0, bottom: 4.0),
        child: Row(
          children: [
            Icon(icon, color: const Color(0xFF5A8F7B), size: 22),
            const SizedBox(width: 16),
            Expanded(
              child: TextField(
                controller: controller,
                keyboardType: inputType,
                decoration: InputDecoration(
                    labelText: title,
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 0),
                    floatingLabelBehavior: FloatingLabelBehavior.auto,
                    labelStyle: TextStyle(color: Colors.grey[600], fontSize: 15)
                ),
                style: TextStyle(color: Colors.grey[850], fontSize: 16, fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDisplayInfoTile(IconData icon, String title, String? value, ThemeData theme) {
    return Card(
      elevation: 1.5,
      margin: const EdgeInsets.symmetric(vertical: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
        child: Row(
          children: [
            Icon(icon, color: const Color(0xFF5A8F7B), size: 22),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title,
                    style: TextStyle(color: Colors.grey[600], fontSize: 13),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    value != null && value.isNotEmpty ? value : 'N/A',
                    style: TextStyle(color: Colors.grey[850], fontSize: 16, fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }


  Widget _buildEditableLocationTile(IconData icon, String title, TextEditingController controller, ThemeData theme) {
    return Card(
      elevation: 1.5,
      margin: const EdgeInsets.symmetric(vertical: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.only(left: 16.0, right: 0.0, top: 4.0, bottom: 4.0),
        child: Row(
          children: [
            Icon(icon, color: const Color(0xFF5A8F7B), size: 22),
            const SizedBox(width: 16),
            Expanded(
              child: TextField(
                controller: controller,
                decoration: InputDecoration(
                    labelText: title,
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 0),
                    floatingLabelBehavior: FloatingLabelBehavior.auto,
                    labelStyle: TextStyle(color: Colors.grey[600], fontSize: 15)
                ),
                style: TextStyle(color: Colors.grey[850], fontSize: 16, fontWeight: FontWeight.w500),
                maxLines: null,
              ),
            ),
            IconButton(
              icon: Icon(Icons.my_location, color: Colors.green.shade600, size: 22),
              onPressed: _getCurrentLocation,
              tooltip: "Use Current Location",
            ),
          ],
        ),
      ),
    );
  }
}