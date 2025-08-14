import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:another_flushbar/flushbar.dart';
import 'login.dart';
import 'choose.dart'; // Ensure this import is correct

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final TextEditingController username = TextEditingController();
  final TextEditingController emailControl = TextEditingController();
  final TextEditingController phoneControl = TextEditingController();
  final TextEditingController passwordCheck = TextEditingController();
  final TextEditingController confirmpassword = TextEditingController();
  // *** Default role MUST be one of the valid options ***
  String selectedUserRole = "Household"; // Default role

  // registerUser function remains the same as before
  Future<void> registerUser() async {
    // --- Basic Client-Side Validation ---
    if (username.text.isEmpty || emailControl.text.isEmpty || phoneControl.text.isEmpty || passwordCheck.text.isEmpty || confirmpassword.text.isEmpty) {
      _showFlushbar("Please fill in all fields.", Colors.orangeAccent);
      return;
    }
    if (!RegExp(r"^[a-zA-Z0-9.a-zA-Z0-9.!#$%&'*+-/=?^_`{|}~]+@[a-zA-Z0-9]+\.[a-zA-Z]+").hasMatch(emailControl.text.trim())) {
      _showFlushbar("Please enter a valid email address.", Colors.orangeAccent);
      return;
    }
    // Basic phone number check (example: at least 7 digits) - adjust as needed
    if (phoneControl.text.replaceAll(RegExp(r'\D'), '').length < 7) {
      _showFlushbar("Please enter a valid phone number.", Colors.orangeAccent);
      return;
    }
    if (passwordCheck.text.length < 8) {
      _showFlushbar("Password must be at least 8 characters long.", Colors.orangeAccent);
      return;
    }
    if (passwordCheck.text != confirmpassword.text) {
      _showFlushbar("Passwords do not match.", Colors.redAccent);
      return;
    }

    // Show loading indicator
    _showFlushbar("Registering...", Colors.blueGrey, duration: null);

    // --- API Call ---
    try {
      await dotenv.load(fileName: '.env');
      String? serverIp = dotenv.env['ENVIRONMENT'] == 'dev'
          ? dotenv.env['DB_HOST_EMU']
          : dotenv.env['DB_HOST_IP'];
      if (serverIp == null) {
        throw Exception("Server IP not configured in .env file.");
      }
      String uri = "http://$serverIp/waste_less_chef/register.php";


      final response = await http.post(
        Uri.parse(uri),
        // Send as form data
        // headers: {"Content-Type": "application/x-www-form-urlencoded"}, // Optional: PHP usually handles this
        body: {
          "username": username.text.trim(),
          "email": emailControl.text.trim(),
          "phone": phoneControl.text.trim(),
          "password": passwordCheck.text, // Send the password
          "role": selectedUserRole, // Send the selected role
        },
      ).timeout(const Duration(seconds: 15));

      // Dismiss loading indicator
      Navigator.maybePop(context);


      // --- Handle Response ---
      if (response.statusCode == 200) {
        final responseData = json.decode(response.body);
        if (responseData is Map<String, dynamic> && responseData["status"] == "success") {
          _showFlushbar("Registration Successful! Redirecting to login...", Colors.green);
          // Navigate to Login after a delay
          Future.delayed(const Duration(seconds: 2), () {
            // Ensure context is still valid before navigating
            if (mounted) {
              Navigator.pushReplacement( // Use pushReplacement
                  context, MaterialPageRoute(builder: (context) => const LoginPage()));
            }
          });
        } else if (responseData is Map<String, dynamic> && responseData["message"] != null) {
          // API returned an error status or message
          _showFlushbar(responseData["message"], Colors.redAccent);
        } else {
          // Unexpected JSON structure
          _showFlushbar("Received an invalid response from the server.", Colors.redAccent);
          print("Invalid JSON Response: ${response.body}");
        }
      } else {
        // HTTP error
        _showFlushbar("Error: ${response.statusCode}. Could not complete registration.", Colors.redAccent);
        print("HTTP Error ${response.statusCode}: ${response.body}");
      }

    } catch (e, stackTrace) {
      Navigator.maybePop(context); // Dismiss loading indicator on error
      _showFlushbar("An error occurred: ${e.toString()}", Colors.redAccent);
      print("Registration Exception: $e");
      print("Stack Trace: $stackTrace");
    }
  }

  // _showFlushbar function remains the same
  void _showFlushbar(String message, Color color, {Duration? duration = const Duration(seconds: 3)}) {
    if (!mounted) return; // Check if widget is still mounted
    Flushbar(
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

  @override
  Widget build(BuildContext context) {
    // Define colors
    const Color primaryColor = Color(0xFF5A8F7B);
    const Color backgroundColor = Color(0xFFD4ECDD);
    const Color darkTextColor = Color(0xFF2E4A3F);
    const Color cardColor = Colors.white;

    return Scaffold(
      backgroundColor: backgroundColor,
      body: Stack( // Use Stack for positioning the back button over the content
        children: [
          Center( // Center the main content
            child: SingleChildScrollView( // Allow scrolling
              padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 60), // Add vertical padding too
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                mainAxisAlignment: MainAxisAlignment.center, // Center vertically too (helps within SingleChildScrollView)
                children: [
                  // Optional: Logo or Image
                  // Image.asset('images/logo.png', height: 80),
                  // SizedBox(height: 20),

                  // Title
                  Text(
                    'Create Account', // Changed title slightly
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      color: darkTextColor,
                      letterSpacing: 1.2,
                      shadows: [ Shadow( color: Colors.black.withOpacity(0.1), blurRadius: 2, offset: Offset(1, 1), ),],
                    ),
                  ),
                  const SizedBox(height: 25), // Increased spacing

                  // Input Fields
                  _buildTextField("Username", username, false, inputType: TextInputType.name),
                  _buildTextField("Email Address", emailControl, false, inputType: TextInputType.emailAddress),
                  _buildTextField("Phone Number", phoneControl, false, inputType: TextInputType.phone),
                  _buildDropdown(), // Role Dropdown
                  _buildTextField("Password (min 8 chars)", passwordCheck, true),
                  _buildTextField("Confirm Password", confirmpassword, true),
                  const SizedBox(height: 30), // Increased spacing

                  // Register Button
                  ElevatedButton(
                    onPressed: registerUser,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryColor,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(double.infinity, 50), // Make button wider
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)), // Match text field radius
                      elevation: 3,
                    ),
                    child: const Text("Register", style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(height: 15),
                  // Link to Login
                  TextButton(
                    onPressed: () {
                      Navigator.pushReplacement(context, MaterialPageRoute(builder: (context) => const LoginPage()));
                    },
                    child: Text(
                      "Already have an account? Log In",
                      style: TextStyle(color: primaryColor, fontWeight: FontWeight.w500),
                    ),
                  )
                ],
              ),
            ),
          ),
          // Back Button positioned absolutely
          Positioned(
            top: MediaQuery.of(context).padding.top + 5, // Position below status bar
            left: 15,
            child: IconButton(
              icon: const Icon(Icons.arrow_back, color: darkTextColor, size: 30),
              tooltip: 'Back to Choose Screen',
              onPressed: () {
                // Go back to Choose screen
                Navigator.pushReplacement(
                  context,
                  MaterialPageRoute(builder: (context) => const ChooseScreen()),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // Helper for TextFields with better styling
  Widget _buildTextField(String label, TextEditingController controller, bool isPassword, {TextInputType inputType = TextInputType.text}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: TextField(
        controller: controller,
        obscureText: isPassword,
        keyboardType: inputType,
        decoration: InputDecoration(
          hintText: label, // Use hintText instead of labelText
          hintStyle: TextStyle(color: Colors.grey[600], fontSize: 15),
          filled: true,
          fillColor: Colors.white.withOpacity(0.95),
          contentPadding: const EdgeInsets.symmetric(vertical: 16, horizontal: 15),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none, // No border by default
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: Colors.grey.shade300),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Color(0xFF5A8F7B), width: 1.5),
          ),
        ),
        style: const TextStyle(color: Colors.black87, fontSize: 16),
      ),
    );
  }

  // Helper for Dropdown - Modified List
  Widget _buildDropdown() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: DropdownButtonFormField<String>(
        value: selectedUserRole, // Current selected value
        // *** UPDATED ITEMS: Removed 'Foodbank' ***
        items: ['Household', 'Restaurant']
            .map((role) => DropdownMenuItem(
          value: role,
          child: Text(role, style: const TextStyle(fontSize: 16)),
        ))
            .toList(),
        onChanged: (value) {
          if (value != null) { // Ensure value is not null
            setState(() => selectedUserRole = value);
          }
        },
        decoration: InputDecoration(
          // Use labelText here as it floats nicely
          labelText: "Select User Role",
          labelStyle: TextStyle(color: Colors.grey[700], fontSize: 16),
          filled: true,
          fillColor: Colors.white.withOpacity(0.95),
          contentPadding: const EdgeInsets.symmetric(vertical: 16, horizontal: 15),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: Colors.grey.shade300),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Color(0xFF5A8F7B), width: 1.5),
          ),
        ),
        dropdownColor: Colors.white, // Background color of dropdown items
      ),
    );
  }
}