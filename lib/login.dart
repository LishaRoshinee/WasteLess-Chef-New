// login.dart
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:another_flushbar/flushbar.dart';

import 'home.dart';
import 'rider/rider_home_screen.dart';
import 'foodbank/foodbank_home_screen.dart';
import 'choose.dart';
import 'forgot_password.dart';

import 'session_manager.dart'; // For Household/Restaurant users
import 'rider/rider_session_manager.dart';
import 'foodbank/foodbank_session_manager.dart'; // *** IMPORT FoodbankSessionManager ***

class LoginPage extends StatelessWidget {
  const LoginPage({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: LoginStylePage(),
      theme: ThemeData(
          primaryColor: const Color(0xFF5A8F7B),
          scaffoldBackgroundColor: const Color(0xFFD4ECDD),
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF5A8F7B))),
      debugShowCheckedModeBanner: false,
    );
  }
}

// *** MODIFIED PART 1: Converted to StatefulWidget ***
class LoginStylePage extends StatefulWidget {
  LoginStylePage({super.key});

  @override
  State<LoginStylePage> createState() => _LoginStylePageState();
}

class _LoginStylePageState extends State<LoginStylePage> {
  final TextEditingController emailController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();
  // *** ADDED: State variable for password visibility ***
  bool _isPasswordObscured = true;

  @override
  void dispose() {
    // Clean up the controllers when the widget is disposed.
    emailController.dispose();
    passwordController.dispose();
    super.dispose();
  }
  // *** END OF MODIFIED PART 1 ***

  Future<void> loginUser(BuildContext context) async {
    // It's good practice to load dotenv once at app startup, e.g., in main.dart
    // If not, loading it here is okay but less efficient if loginUser is called multiple times.
    if (!dotenv.isInitialized) {
      await dotenv.load(fileName: '.env');
    }
    String? serverIp;

    final String email = emailController.text.trim();
    final String password = passwordController.text.trim();

    if (email.isEmpty || password.isEmpty) {
      _showFlushbar(context, "Please enter both email and password.", Colors.orangeAccent);
      return;
    }
    if (!RegExp(r"^[a-zA-Z0-9.a-zA-Z0-9.!#$%&'*+-/=?^_`{|}~]+@[a-zA-Z0-9]+\.[a-zA-Z]+").hasMatch(email)) {
      _showFlushbar(context, "Please enter a valid email address.", Colors.orangeAccent);
      return;
    }



    try {
      serverIp = dotenv.env['ENVIRONMENT'] == 'dev'
          ? dotenv.env['DB_HOST_EMU']
          : dotenv.env['DB_HOST_IP'];

      if (serverIp == null || serverIp.isEmpty) {
        _showFlushbar(context, "Server configuration error. Please try again later.", Colors.redAccent);
        print("Login Error: Server IP not configured in .env");
        // Dismiss loading flushbar if it was shown
        await Flushbar(message: "").dismiss(); // Dismiss any active flushbar
        return;
      }

      String uri = "http://$serverIp/waste_less_chef/login.php";

      var res = await http.post(
        Uri.parse(uri),
        headers: {
          "Content-Type": "application/json; charset=UTF-8",
          "Accept": "application/json",
        },
        body: jsonEncode({
          "email": email,
          "password": password,
        }),
      ).timeout(const Duration(seconds: 20)); // Increased timeout slightly

      // Dismiss loading flushbar
      await Flushbar(message: "").dismiss(); // Dismiss any active flushbar by creating a dummy one and dismissing it.
      // A more robust way is to hold a reference to the loading Flushbar.

      if (res.statusCode == 200) {
        var response = jsonDecode(res.body);

        if (response is Map<String, dynamic> && response["success"] == true) {
          if (response["data"] != null &&
              response["data"]["userid"] != null &&
              response["data"]["username"] != null && // 'username' is the common key from PHP
              response["data"]["role"] != null &&
              response["data"]["email"] != null) {

            String role = response["data"]["role"];
            String token = response["token"] ?? "";

            String userIdString = response["data"]["userid"].toString();
            int? userIdInt = int.tryParse(userIdString); // Common for all roles needing int ID
            String nameOrUsername = response["data"]["username"]; // PHP sends 'username' for all
            String userEmail = response["data"]["email"];
            String? location = response["data"]["location"]; // Location from PHP, can be null

            String? profileImageUrl = response["data"]["profile_image"];
            print("Extracted profileImageUrl from response: $profileImageUrl"); // Debug: Print extracted URL

            if (profileImageUrl != null && profileImageUrl.isNotEmpty && !profileImageUrl.startsWith('http')) {
              // Construct the base URL for images. Adjust if your image path is different.
              // This should match how images are served by your web server.
              // Example: http://your_server_ip/waste_less_chef/
              String imageBaseUrl = "http://$serverIp/waste_less_chef/"; // Ensure serverIp is defined in this scope
              // Ensure no double slashes
              if (imageBaseUrl.endsWith('/') && profileImageUrl.startsWith('/')) {
                profileImageUrl = imageBaseUrl + profileImageUrl.substring(1);
              } else if (!imageBaseUrl.endsWith('/') && !profileImageUrl.startsWith('/')) {
                profileImageUrl = imageBaseUrl + '/' + profileImageUrl;
              } else {
                profileImageUrl = imageBaseUrl + profileImageUrl;
              }
              // print("Constructed fullProfileImageUrl in login.dart: $profileImageUrl"); // DEBUG: Check constructed URL
            }
            // *** EDITED PART ENDS HERE ***
            if (role == "Rider") {
              if (userIdInt != null && location != null) { // Rider location is mandatory
                await RiderSessionManager.createSession(
                  userIdInt,
                  nameOrUsername, // Rider's name
                  userEmail,
                  location,
                  token,
                );
                _showFlushbar(context, "Rider login successful!", Colors.green);
              } else {
                _showFlushbar(context, "Rider login failed: Missing ID or location data.", Colors.redAccent);
                print("Rider data missing: UserIDInt: $userIdInt, Location: $location");
                return;
              }
            } else if (role == "Foodbank") { // *** USE FoodbankSessionManager ***
              if (userIdInt != null) {
                await FoodbankSessionManager.createSession(
                  foodbankId: userIdInt,
                  name: nameOrUsername, // Foodbank's name
                  email: userEmail,
                  location: location, // Location can be optional for foodbank
                  token: token,
                );
                _showFlushbar(context, "Foodbank login successful!", Colors.green);
              } else {
                _showFlushbar(context, "Foodbank login failed: Missing ID.", Colors.redAccent);
                print("Foodbank data missing: UserIDInt: $userIdInt");
                return;
              }
            } else { // Household, Restaurant
              SessionManager.startSession(
                token,
                userIdString,
                nameOrUsername, // User's username
                role,
                userEmail,
                profileImageUrl, // Pass the profile image URL here
                // Existing SessionManager doesn't handle location.
                // If needed, SessionManager.startSession would need to be updated.
              );
              _showFlushbar(context, "Login successful!", Colors.green);
            }

            await Future.delayed(const Duration(milliseconds: 1200)); // Give time for flushbar

            // Navigation
            if (!context.mounted) return; // Check if context is still valid
            if (role == "Rider") {
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (context) => const RiderHomeScreen()),
              );
            } else if (role == "Foodbank") {
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (context) => const FoodbankHomeScreen()),
              );
            } else if (role == "Household" || role == "Restaurant") {
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (context) => HomeScreen()),
              );
            } else {
              _showFlushbar(context, "Login successful, but role '$role' is unrecognized.", Colors.orangeAccent);
              Navigator.pushReplacement(context, MaterialPageRoute(builder: (context) => const ChooseScreen()));
            }

          } else {
            _showFlushbar(context, "Login failed: Invalid response data from server.", Colors.redAccent);
            print("Invalid response data: ${res.body}");
          }
        } else {
          _showFlushbar(context, response["message"] ?? "Invalid credentials or server error.", Colors.redAccent);
        }
      } else {
        _showFlushbar(context, "Error: ${res.statusCode}. Could not connect to the server.", Colors.redAccent);
        print("HTTP Error ${res.statusCode}: ${res.body}");
      }
    } on http.ClientException catch (e) { // More specific catch for network issues
      await Flushbar(message: "").dismiss();
      _showFlushbar(context, "Network error: Could not connect. Please check your connection.", Colors.redAccent);
      print("Login ClientException: $e");
    }
  }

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


  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.of(context).size.height;
    final screenWidth = MediaQuery.of(context).size.width;
    const Color primaryColor = Color(0xFF5A8F7B);
    const Color darkTextColor = Color(0xFF2e4a3f);

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: screenWidth * 0.07),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(height: screenHeight * 0.05),
                Align(
                  alignment: Alignment.topLeft,
                  child: IconButton(
                    icon: const Icon(Icons.arrow_back, color: darkTextColor, size: 30),
                    onPressed: () {
                      // Ensure context is valid before popping/pushing
                      if (Navigator.canPop(context)) {
                        Navigator.pop(context);
                      } else {
                        Navigator.pushReplacement(context, MaterialPageRoute(builder: (context) => const ChooseScreen()));
                      }
                    },
                  ),
                ),
                SizedBox(height: screenHeight * 0.02),
                Text(
                  'Login',
                  style: TextStyle(
                    fontSize: screenHeight * 0.045,
                    fontWeight: FontWeight.w600,
                    color: darkTextColor,
                    letterSpacing: 1.5,
                    shadows: [
                      Shadow( color: Colors.black.withOpacity(0.1), blurRadius: 2, offset: const Offset(1, 1),),
                    ],
                  ),
                ),
                SizedBox(height: screenHeight * 0.01),
                Image.asset(
                  'images/login.png',
                  height: screenHeight * 0.28,
                  errorBuilder: (context, error, stackTrace) => const Icon(Icons.error, size: 50),
                ),
                SizedBox(height: screenHeight * 0.03),
                _buildTextField(
                    emailController,
                    "Email Address",
                    inputType: TextInputType.emailAddress
                ),
                SizedBox(height: screenHeight * 0.02),

                // *** MODIFIED PART 2: Password TextField with Suffix Icon ***
                TextField(
                  controller: passwordController,
                  obscureText: _isPasswordObscured, // Use state variable here
                  decoration: InputDecoration(
                    hintText: "Password",
                    hintStyle: const TextStyle(color: Colors.grey, fontSize: 14),
                    filled: true,
                    fillColor: Colors.white.withOpacity(0.9),
                    contentPadding: const EdgeInsets.symmetric(vertical: 16.0, horizontal: 15.0),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10.0),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10.0),
                      borderSide: BorderSide(color: Colors.grey.shade300),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10.0),
                      borderSide: const BorderSide(color: Color(0xFF5A8F7B), width: 1.5),
                    ),
                    errorBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10.0),
                      borderSide: const BorderSide(color: Colors.redAccent, width: 1.0),
                    ),
                    focusedErrorBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10.0),
                      borderSide: const BorderSide(color: Colors.redAccent, width: 1.5),
                    ),
                    // ADDED Suffix Icon for visibility toggle
                    suffixIcon: IconButton(
                      icon: Icon(
                        _isPasswordObscured ? Icons.visibility_off : Icons.visibility,
                        color: Colors.grey[600],
                      ),
                      onPressed: () {
                        // Update the state to toggle password visibility
                        setState(() {
                          _isPasswordObscured = !_isPasswordObscured;
                        });
                      },
                    ),
                  ),
                  style: const TextStyle(color: Colors.black87, fontSize: 15),
                ),
                // *** END OF MODIFIED PART 2 ***

                SizedBox(height: screenHeight * 0.01),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (context) => const ForgotPassword()),
                      );
                    },
                    child: const Text(
                      'Forgot Password?',
                      style: TextStyle(color: primaryColor, fontWeight: FontWeight.w500),
                    ),
                  ),
                ),
                SizedBox(height: screenHeight * 0.04),
                ElevatedButton(
                  onPressed: () => loginUser(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primaryColor,
                    padding: EdgeInsets.symmetric(
                      vertical: screenHeight * 0.018,
                      horizontal: screenWidth * 0.25,
                    ),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30.0)),
                    elevation: 3,
                  ),
                  child: Text(
                    'Login',
                    style: TextStyle(
                      fontSize: screenHeight * 0.022,
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                SizedBox(height: screenHeight * 0.05), // Add some padding at the bottom
              ],
            ),
          ),
        ),
      ),
    );
  }

  // This helper is now only used for the email field, which is fine.
  Widget _buildTextField(
      TextEditingController controller,
      String label,
      {bool isPassword = false, // This parameter is no longer used but doesn't hurt to keep
        TextInputType inputType = TextInputType.text}) {
    return TextField(
      controller: controller,
      obscureText: isPassword,
      keyboardType: inputType,
      decoration: InputDecoration(
        hintText: label,
        hintStyle: const TextStyle(color: Colors.grey, fontSize: 14),
        filled: true,
        fillColor: Colors.white.withOpacity(0.9),
        contentPadding: const EdgeInsets.symmetric(vertical: 16.0, horizontal: 15.0),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10.0),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10.0),
          borderSide: BorderSide(color: Colors.grey.shade300),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10.0),
          borderSide: const BorderSide(color: Color(0xFF5A8F7B), width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10.0),
          borderSide: const BorderSide(color: Colors.redAccent, width: 1.0),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10.0),
          borderSide: const BorderSide(color: Colors.redAccent, width: 1.5),
        ),
      ),
      style: const TextStyle(color: Colors.black87, fontSize: 15),
    );
  }
}