// forgot_password.dart
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'verify_code.dart';
import 'login.dart';
import 'dart:convert';

class ResetPassword extends StatelessWidget {
  const ResetPassword({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: ForgotPassword(),
      debugShowCheckedModeBanner: false,
    );
  }
}

class ForgotPassword extends StatefulWidget {
  const ForgotPassword({super.key});

  @override
  _ForgotPasswordState createState() => _ForgotPasswordState();
}

class _ForgotPasswordState extends State<ForgotPassword> {
  final TextEditingController emailController = TextEditingController();
  bool isLoading = false;

  void sendVerificationEmail() async {
    if (dotenv.isInitialized == false) {
      await dotenv.load(fileName: ".env");
    }

    final String? serverIp = dotenv.env['ENVIRONMENT'] == 'dev'
        ? dotenv.env['DB_HOST_EMU']
        : dotenv.env['DB_HOST_IP'];

    if (serverIp == null) {
      _showPopupMessage("Error", "Server IP is not set in .env file.");
      return;
    }

    final String email = emailController.text.trim();

    if (email.isEmpty || !RegExp(r'^[^@]+@[^@]+\.[^@]+').hasMatch(email)) {
      _showPopupMessage("Invalid Email", "Please enter a valid email address.");
      return;
    }

    setState(() {
      isLoading = true;
    });

    final url = Uri.parse('http://$serverIp/waste_less_chef/forgot_password.php');

    try {
      final response = await http.post(
        url,
        headers: {"Content-Type": "application/x-www-form-urlencoded"},
        body: {'email': email},
      ).timeout(const Duration(seconds: 10));

      setState(() {
        isLoading = false;
      });

      final responseData = json.decode(response.body);
      if (response.statusCode == 200) {
        if (responseData['status'] == 'success') {
          _showPopupMessage(
            "Email Sent",
            "A verification email has been sent successfully.",
            onClose: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const VerifyCodePage()),
              );
            },
          );
        } else {
          _showPopupMessage("Error", responseData['message'] ?? "Failed to send email.");
        }
      } else {
        _showPopupMessage("Server Error", "Unable to send the request. Please try again later.");
      }
    } catch (e) {
      setState(() {
        isLoading = false;
      });
      _showPopupMessage("Error", "Unexpected error occurred: ${e.toString()}");
    }
  }

  void _showPopupMessage(String title, String message, {VoidCallback? onClose}) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                if (onClose != null) onClose();
              },
              child: Text("OK"),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.of(context).size.height;
    final screenWidth = MediaQuery.of(context).size.width;

    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        color: const Color(0xFFD4ECDD), // Updated Soft Green Background
        child: SingleChildScrollView(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: screenWidth * 0.07),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(height: screenHeight * 0.09),
                Align(
                  alignment: Alignment.topLeft,
                  child: IconButton(
                    icon: const Icon(Icons.arrow_back, color: Colors.black87, size: 30),
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (context) => LoginPage()),
                      );
                    },
                  ),
                ),
                SizedBox(height: screenHeight * 0.05),
                Image.asset(
                  'images/password.png',
                  height: screenHeight * 0.2,
                  width: screenWidth * 0.5,
                ),
                SizedBox(height: screenHeight * 0.01),
                Text(
                  "Reset Password",
                  style: TextStyle(
                    fontSize: screenHeight * 0.035,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                  ),
                ),
                SizedBox(height: screenHeight * 0.04),
                TextField(
                  controller: emailController,
                  style: TextStyle(color: Colors.black87),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: Colors.white.withOpacity(0.8),
                    hintText: 'Enter your email',
                    hintStyle: const TextStyle(color: Colors.grey),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: Color(0xFF5A8F7B), width: 2),
                    ),
                  ),
                ),
                SizedBox(height: screenHeight * 0.03),
                ElevatedButton(
                  onPressed: isLoading ? null : sendVerificationEmail,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF5A8F7B), // Updated Button Color
                    padding: EdgeInsets.symmetric(
                      horizontal: screenWidth * 0.1,
                      vertical: screenHeight * 0.02,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10.0),
                    ),
                  ),
                  child: isLoading
                      ? const CircularProgressIndicator(color: Colors.white)
                      : Text(
                    "Send verification email",
                    style: TextStyle(fontSize: screenHeight * 0.022, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}