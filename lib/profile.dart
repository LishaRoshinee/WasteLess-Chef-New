// profile.dart
import 'package:flutter/material.dart';
import 'package:waste_less_chef/sidebar.dart';
import 'package:waste_less_chef/bottom_bar.dart';
import 'package:waste_less_chef/session_manager.dart';
import 'package:image_picker/image_picker.dart';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import 'package:another_flushbar/flushbar.dart'; // Import for Flushbar

import 'home.dart';

class ProfileScreen extends StatefulWidget {
  @override
  _ProfileScreenState createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late TextEditingController _emailController;
  late TextEditingController _phoneController;
  late TextEditingController _locationController;
  File? _profileImage;
  String? _selectedRole;
  bool _isEditing = false;
  bool _isLoading = false;
  bool _isFetching = true;
  String? _profileImageUrl;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController();
    _phoneController = TextEditingController();
    _locationController = TextEditingController();
    _selectedRole = SessionManager.role;
    _fetchUserProfile();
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

  Future<void> _getCurrentLocation() async {
    bool serviceEnabled;
    LocationPermission permission;

    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      _showFlushbar(context, 'Location services are disabled.', Colors.redAccent);
      return;
    }

    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.deniedForever ||
          permission == LocationPermission.denied) {
        _showFlushbar(context, 'Location permission denied.', Colors.redAccent);
        return;
      }
    }

    final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high);
    final placemarks = await placemarkFromCoordinates(
        position.latitude, position.longitude);

    if (placemarks.isNotEmpty) {
      final Placemark place = placemarks[0];
      final address = '${place.street}, ${place.locality}, ${place.administrativeArea}, ${place.country}';
      if (mounted) {
        setState(() {
          _locationController.text = address;
        });
      }
    }
  }

  Future<void> _fetchUserProfile() async {
    try {
      await dotenv.load(fileName: '.env');
      String? serverIp = dotenv.env['ENVIRONMENT'] == 'dev'
          ? dotenv.env['DB_HOST_EMU']
          : dotenv.env['DB_HOST_IP'];
      String uri = "http://$serverIp/waste_less_chef/get_profile.php";

      var response = await http.post(
        Uri.parse(uri),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({
          "user_id": SessionManager.getUserId() ?? '', // Ensure non-null value
        }),
      ).timeout(Duration(seconds: 10));

      if (response.statusCode == 200) {
        var data = jsonDecode(response.body);
        if (data['success']) {
          if (mounted) {
            setState(() {
              _emailController.text = data['email'] ?? '';
              _phoneController.text = data['phone'] ?? '';
              _locationController.text = data['location'] ?? '';
              _selectedRole = data['role'] ?? '';
              _profileImageUrl = data['profile_image']?.isNotEmpty == true
                  ? "http://$serverIp/waste_less_chef/${data['profile_image']}"
                  : null;
              _isFetching = false;
            });
          }
        } else {
          if (mounted) {
            setState(() {
              _isFetching = false;
            });
            _showFlushbar(context, data['message'] ?? 'Failed to fetch profile', Colors.redAccent);
          }
        }
      } else {
        if (mounted) {
          setState(() {
            _isFetching = false;
          });
          _showFlushbar(context, 'Server error: ${response.statusCode}', Colors.redAccent);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isFetching = false;
        });
        _showFlushbar(context, 'Error: $e', Colors.redAccent);
      }
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _phoneController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(source: ImageSource.gallery);

    if (pickedFile != null) {
      setState(() {
        _profileImage = File(pickedFile.path);
      });
    }
  }

  Future<void> _updateProfile() async {
    setState(() {
      _isLoading = true;
    });

    try {
      await dotenv.load(fileName: '.env');
      String? serverIp = dotenv.env['ENVIRONMENT'] == 'dev'
          ? dotenv.env['DB_HOST_EMU']
          : dotenv.env['DB_HOST_IP'];
      String uri = "http://$serverIp/waste_less_chef/update_profile.php";

      var request = http.MultipartRequest('POST', Uri.parse(uri));

      request.fields['user_id'] = SessionManager.getUserId() ?? '';
      request.fields['email'] = _emailController.text;
      request.fields['phone'] = _phoneController.text;
      request.fields['location'] = _locationController.text;
      request.fields['role'] = _selectedRole ?? '';

      if (_profileImage != null) {
        request.files.add(
          await http.MultipartFile.fromPath(
            'profile_image',
            _profileImage!.path,
          ),
        );
      }

      var response = await request.send();
      var responseData = await response.stream.bytesToString();
      var jsonResponse = jsonDecode(responseData);

      if (response.statusCode == 200 && jsonResponse['success']) {
        SessionManager.email = _emailController.text;
        SessionManager.role = _selectedRole;

        await _fetchUserProfile();

        _showFlushbar(context, 'Profile updated successfully', Colors.green);

        setState(() {
          _isEditing = false;
        });
      } else {
        _showFlushbar(context, jsonResponse['message'] ?? 'Failed to update profile', Colors.redAccent);
      }
    } catch (e) {
      _showFlushbar(context, 'Error: $e', Colors.redAccent);
    } finally {
      if(mounted){
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    String? username = SessionManager.getUsername() ?? "User";

    return Scaffold(
      backgroundColor: Colors.white,
      drawer: Sidebar(),
      appBar: AppBar(
        backgroundColor: const Color(0xFF5A8F7B),
        title: const Text('MY PROFILE', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(builder: (context) => HomeScreen()),
            );
          },
        ),
        actions: [
          IconButton(
            icon: Icon(_isEditing ? Icons.save : Icons.edit),
            onPressed: () {
              if (_isEditing) {
                _updateProfile();
              } else {
                setState(() {
                  _isEditing = true;
                });
              }
            },
          ),
        ],
      ),
      bottomNavigationBar: BottomBar(selectedIndex: 4),
      body: _isLoading || _isFetching
          ? Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
        padding: EdgeInsets.all(20),
        child: Column(
          children: [
            GestureDetector(
              onTap: _isEditing ? _pickImage : null,
              child: CircleAvatar(
                radius: 50,
                backgroundColor: Color(0xFF5A8F7B),
                backgroundImage: _profileImage != null
                    ? FileImage(_profileImage!)
                    : _profileImageUrl != null
                    ? NetworkImage(_profileImageUrl!) as ImageProvider
                    : null,
                child: _profileImage == null && _profileImageUrl == null
                    ? Icon(Icons.person, size: 50, color: Colors.white)
                    : null,
              ),
            ),
            SizedBox(height: 20),
            Text(username, style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            if (!_isEditing)
              Text(_selectedRole ?? "Unknown", style: TextStyle(fontSize: 16, color: Colors.grey[600])),
            SizedBox(height: 30),
            _isEditing ? _buildEditableInfoTile(Icons.email, "Email", _emailController) : _buildInfoTile(Icons.email, "Email", _emailController.text),
            _isEditing ? _buildRoleDropdown() : _buildInfoTile(Icons.verified_user, "Role", _selectedRole ?? "Unknown"),
            _isEditing ? _buildEditableInfoTile(Icons.phone, "Phone", _phoneController) : _buildInfoTile(Icons.phone, "Phone", _phoneController.text.isNotEmpty ? _phoneController.text : "Not set"),
            _isEditing
                ? Card(
              elevation: 2,
              margin: EdgeInsets.symmetric(vertical: 8),
              child: ListTile(
                leading: Icon(Icons.location_on, color: Color(0xFF5A8F7B)),
                title: Text("Location"),
                subtitle: TextField(
                  controller: _locationController,
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    suffixIcon: IconButton(
                      icon: Icon(Icons.my_location, color: Colors.green),
                      onPressed: _getCurrentLocation,
                    ),
                  ),
                ),
              ),
            )
                : _buildInfoTile(Icons.location_on, "Location", _locationController.text.isNotEmpty ? _locationController.text : "Not set"),
            SizedBox(height: 30),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoTile(IconData icon, String title, String subtitle) {
    return Card(
      elevation: 2,
      margin: EdgeInsets.symmetric(vertical: 8),
      child: ListTile(
        leading: Icon(icon, color: Color(0xFF5A8F7B)),
        title: Text(title),
        subtitle: Text(subtitle),
      ),
    );
  }

  Widget _buildEditableInfoTile(IconData icon, String title, TextEditingController controller) {
    return Card(
      elevation: 2,
      margin: EdgeInsets.symmetric(vertical: 8),
      child: ListTile(
        leading: Icon(icon, color: Color(0xFF5A8F7B)),
        title: Text(title),
        subtitle: TextField(
          controller: controller,
          decoration: InputDecoration(border: InputBorder.none),
        ),
      ),
    );
  }

  Widget _buildRoleDropdown() {
    return Card(
      elevation: 2,
      margin: EdgeInsets.symmetric(vertical: 8),
      child: ListTile(
        leading: Icon(Icons.verified_user, color: Color(0xFF5A8F7B)),
        title: Text("Role"),
        subtitle: DropdownButton<String>(
          value: _selectedRole,
          isExpanded: true,
          items: <String>['Household', 'Restaurant']
              .map<DropdownMenuItem<String>>((String value) => DropdownMenuItem<String>(
            value: value,
            child: Text(value),
          ))
              .toList(),
          onChanged: _isEditing ? (String? newValue) => setState(() => _selectedRole = newValue) : null,
        ),
      ),
    );
  }
}