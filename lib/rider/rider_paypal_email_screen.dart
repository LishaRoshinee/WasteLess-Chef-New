// rider/rider_paypal_email_screen.dart
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:waste_less_chef/rider/rider_session_manager.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

class RiderPayPalEmailScreen extends StatefulWidget {
  final String? currentPayPalEmail;

  const RiderPayPalEmailScreen({super.key, this.currentPayPalEmail});

  @override
  State<RiderPayPalEmailScreen> createState() => _RiderPayPalEmailScreenState();
}

class _RiderPayPalEmailScreenState extends State<RiderPayPalEmailScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  bool _isSaving = false;
  String _baseAppUrl = '';

  static const Color primaryColor = Color(0xFF5A8F7B);

  @override
  void initState() {
    super.initState();
    _emailController.text = widget.currentPayPalEmail ?? '';
    _loadConfig();
  }

  Future<void> _loadConfig() async {
    await dotenv.load(fileName: ".env");
    final env = dotenv.env['ENVIRONMENT'];
    final serverIp = env == 'dev' ? dotenv.env['DB_HOST_EMU'] : dotenv.env['DB_HOST_IP'];
    if (mounted) {
      setState(() {
        _baseAppUrl = 'http://$serverIp/waste_less_chef/';
      });
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _savePayPalEmail() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final riderId = await RiderSessionManager.getRiderId();
    if (riderId == null || !mounted || _baseAppUrl.isEmpty) return;

    setState(() => _isSaving = true);

    final String apiUrl = '${_baseAppUrl}rider/update_paypal_email.php';
    try {
      final response = await http.post(
        Uri.parse(apiUrl),
        headers: {'Content-Type': 'application/json; charset=UTF-8'},
        body: json.encode({
          'rider_id': riderId.toString(),
          'paypal_email': _emailController.text,
        }),
      );

      if (mounted) {
        final data = json.decode(response.body);
        _showSnackBar(data['message'] ?? 'An error occurred', isError: data['success'] != true);
        if (data['success'] == true) {
          // Pop and return true to indicate success, triggering a refresh on the previous screen.
          Navigator.of(context).pop(true);
        }
      }
    } catch (e) {
      if (mounted) _showSnackBar('A network error occurred: ${e.toString()}', isError: true);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _showSnackBar(String message, {bool isError = false}) {
    if(!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: isError ? Colors.redAccent : Colors.green,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('PayPal Payout Email'),
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24.0),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.paypal, size: 60, color: primaryColor),
              const SizedBox(height: 16),
              Text('Set Your Payout Email', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text(
                'This is the email address where your earnings will be sent. Please ensure it is a valid and verified PayPal account.',
                style: TextStyle(color: Colors.black54, fontSize: 15),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),
              TextFormField(
                controller: _emailController,
                decoration: const InputDecoration(
                  labelText: 'Your PayPal Email Address',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.alternate_email),
                ),
                keyboardType: TextInputType.emailAddress,
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Please enter an email address';
                  }
                  final bool isValid = RegExp(r"^[a-zA-Z0-9.a-zA-Z0-9.!#$%&'*+-/=?^_`{|}~]+@[a-zA-Z0-9]+\.[a-zA-Z]+").hasMatch(value);
                  if(!isValid) {
                    return 'Please enter a valid email format';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 40),
              _isSaving
                  ? const Center(child: CircularProgressIndicator(color: primaryColor))
                  : ElevatedButton.icon(
                icon: const Icon(Icons.save_alt_outlined),
                label: const Text('Save Email'),
                style: ElevatedButton.styleFrom(
                    backgroundColor: primaryColor,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                onPressed: _savePayPalEmail,
              )
            ],
          ),
        ),
      ),
    );
  }
}