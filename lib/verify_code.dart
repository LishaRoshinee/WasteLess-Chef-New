// verify_code.dart
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';

import 'login.dart';

class VerifyCodePage extends StatefulWidget {
  const VerifyCodePage({super.key});

  @override
  _VerifyCodePageState createState() => _VerifyCodePageState();
}

class _VerifyCodePageState extends State<VerifyCodePage> {
  final TextEditingController codeController = TextEditingController();
  final TextEditingController newPasswordController = TextEditingController();
  final TextEditingController confirmPasswordController = TextEditingController();

  final String? serverIp = dotenv.env['ENVIRONMENT'] == 'dev'
      ? dotenv.env['DB_HOST_EMU']
      : dotenv.env['DB_HOST_IP'];

  Future<void> validateCode() async {
    final String code = codeController.text.trim();
    final String newPassword = newPasswordController.text.trim();
    final String confirmPassword = confirmPasswordController.text.trim();

    if (code.isEmpty || newPassword.isEmpty || confirmPassword.isEmpty) {
      _showPopupMessage("Invalid Input", "All fields are required.");
      return;
    }

    if (newPassword.length < 8) {
      _showPopupMessage("Error", "Password must be at least 8 characters long.");
      return;
    }

    if (newPassword != confirmPassword) {
      _showPopupMessage("Error", "Passwords do not match.");
      return;
    }

    try {
      final url = Uri.parse('http://$serverIp/waste_less_chef/verify_code.php');
      final response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'code': code,
          'new_password': newPassword,
        }),
      );

      if (response.statusCode == 200) {
        final responseData = json.decode(response.body);
        if (responseData['status'] == 'success') {
          _showPopupMessage("Success", "Password reset successfully.", onClose: () {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(builder: (context) => LoginPage()),
            );
          });
        } else {
          _showPopupMessage("Error", responseData['message'] ?? "Error resetting password.");
        }
      } else {
        _showPopupMessage("Server Error", "${response.statusCode}: ${response.reasonPhrase}");
      }
    } catch (e) {
      _showPopupMessage("Error", "An unexpected error occurred: $e");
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
        decoration: BoxDecoration(
          color: Color(0xFFD4ECDD), // Soft Green Background
        ),
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: screenWidth * 0.07),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(height: screenHeight * 0.09),
              Align(
                alignment: Alignment.topLeft,
                child: IconButton(
                  icon: Icon(Icons.arrow_back, color: Colors.black87, size: 30),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
              SizedBox(height: screenHeight * 0.05),
              Text(
                "Reset Password",
                style: TextStyle(fontSize: screenHeight * 0.035, fontWeight: FontWeight.bold, color: Colors.black87),
              ),
              SizedBox(height: screenHeight * 0.04),
              _buildTextField(codeController, "Enter your verification code"),
              SizedBox(height: screenHeight * 0.02),
              _buildTextField(newPasswordController, "Enter new password", obscureText: true),
              SizedBox(height: screenHeight * 0.02),
              _buildTextField(confirmPasswordController, "Re-enter password", obscureText: true),
              SizedBox(height: screenHeight * 0.04),
              ElevatedButton(
                onPressed: validateCode,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Color(0xFF5A8F7B), // Updated Button Color
                  foregroundColor: Colors.white,
                  padding: EdgeInsets.symmetric(horizontal: screenWidth * 0.2, vertical: screenHeight * 0.02),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10.0)),
                ),
                child: Text('Validate', style: TextStyle(fontSize: screenHeight * 0.022, color: Colors.white)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTextField(TextEditingController controller, String hintText, {bool obscureText = false}) {
    return TextField(
      controller: controller,
      obscureText: obscureText,
      style: TextStyle(color: Colors.black87),
      decoration: InputDecoration(
        filled: true,
        fillColor: Colors.white,
        hintText: hintText,
        hintStyle: TextStyle(color: Colors.black54),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: Color(0xFF5A8F7B), width: 2)),
      ),
    );
  }
}