// apply_rider.dart
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter/services.dart'; // For input formatters
import 'package:another_flushbar/flushbar.dart'; // Import for Flushbar

class ApplyRiderPage extends StatefulWidget {
  const ApplyRiderPage({super.key});

  @override
  State<ApplyRiderPage> createState() => _ApplyRiderPageState();
}

class _ApplyRiderPageState extends State<ApplyRiderPage> {
  final _formKey = GlobalKey<FormState>();
  String _apiEndpoint = ''; // Initialize to avoid late initialization error before _loadApiEndpoint completes

  String name = '';
  String phone = '';
  String email = '';
  String reason = '';
  String city = '';
  String vehicleType = '';
  String nric = ''; // New state variable for NRIC
  String vehicleNumberPlate = ''; // New state variable for Vehicle Number Plate

  bool _isLoading = true; // To handle loading state of API endpoint

  @override
  void initState() {
    super.initState();
    _loadApiEndpoint();
  }

  // ADDED NEW FLUSHBAR FUNCTION
  // MODIFIED: Changed return type to Future<dynamic> to allow awaiting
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

  Future<void> _loadApiEndpoint() async {
    try {
      await dotenv.load(fileName: ".env");
      String? env = dotenv.env['ENVIRONMENT'];
      String? serverIp = env == 'dev' ? dotenv.env['DB_HOST_EMU'] : dotenv.env['DB_HOST_IP'];

      if (serverIp != null && serverIp.isNotEmpty) {
        setState(() {
          _apiEndpoint = 'http://$serverIp/waste_less_chef/submit_rider_application.php';
          _isLoading = false;
        });
      } else {
        print("ApplyRiderPage: Server IP not found in .env.");
        setState(() {
          _apiEndpoint = ''; // Set to empty to prevent null errors
          _isLoading = false;
        });
        if (mounted) {
          _showFlushbar(context, 'Error: Server configuration missing.', Colors.redAccent);
        }
      }
    } catch (e) {
      print("ApplyRiderPage: Error loading .env or API endpoint: $e");
      setState(() {
        _apiEndpoint = '';
        _isLoading = false;
      });
      if (mounted) {
        _showFlushbar(context, 'Error loading configuration: $e', Colors.redAccent);
      }
    }
  }

  // List of cities in Malaysia
  List<String> cities = [
    // 🟥 Melaka
    'Melaka City', 'Ayer Keroh', 'Alor Gajah', 'Jasin', 'Masjid Tanah', 'Merlimau',

    // 🟨 Kedah
    'Alor Setar', 'Sungai Petani', 'Kulim', 'Baling', 'Jitra', 'Pendang', 'Yan',
    'Kuala Kedah', 'Langkawi', 'Pokok Sena',

    // 🟦 Kuala Lumpur (Federal Territory)
    'Kuala Lumpur', 'Setapak', 'Bangsar', 'Kepong', 'Cheras', 'Brickfields',
    'Wangsa Maju', 'Titiwangsa', 'Sentul', 'Bukit Bintang',

    // 🟩 Perak
    'Ipoh', 'Taiping', 'Teluk Intan', 'Kuala Kangsar', 'Batu Gajah', 'Lumut',
    'Sitiawan', 'Parit Buntar', 'Kampar', 'Tanjung Malim',

    // 🟫 Johor
    'Johor Bahru', 'Batu Pahat', 'Muar', 'Kluang', 'Segamat', 'Pontian', 'Kulai',
    'Pasir Gudang', 'Kota Tinggi', 'Ulu Tiram',

    // 🟧 Negeri Sembilan
    'Seremban', 'Nilai', 'Port Dickson', 'Bahau', 'Kuala Pilah', 'Rembau',
    'Tampin', 'Gemas',

    // 🟪 Selangor
    'Shah Alam', 'Petaling Jaya', 'Subang Jaya', 'Klang', 'Kajang', 'Ampang',
    'Gombak', 'Rawang', 'Puchong', 'Semenyih', 'Banting', 'Cyberjaya',
    'Selayang', 'Sepang',

    // ⬜ Perlis
    'Kangar', 'Arau', 'Kuala Perlis', 'Padang Besar',

    // 🟨 Terengganu
    'Kuala Terengganu', 'Kuala Dungun', 'Kemaman', 'Marang', 'Besut',
    'Hulu Terengganu', 'Setiu', 'Ajil', 'Jerteh',

    // 🟧 Pahang
    'Kuantan', 'Temerloh', 'Bentong', 'Jerantut', 'Raub', 'Bera',
    'Cameron Highlands', 'Maran', 'Pekan', 'Rompin',

    // 🟩 Penang
    'George Town', 'Butterworth', 'Bukit Mertajam', 'Seberang Jaya',
    'Bayan Lepas', 'Perai', 'Tanjung Bungah', 'Gelugor', 'Nibong Tebal',
    'Balik Pulau',

    // 🟥 Kelantan
    'Kota Bharu', 'Pasir Mas', 'Tanah Merah', 'Tumpat', 'Machang',
    'Kuala Krai', 'Gua Musang', 'Bachok', 'Jeli'
  ];

  // List of vehicle types
  List<String> vehicleTypes = [
    'Motorcycle',
    'Car',
  ];

  // NRIC Formatter - allows digits and optionally hyphens
  FilteringTextInputFormatter nricInputFormatter = FilteringTextInputFormatter.allow(RegExp(r'[0-9-]'));


  Future<void> _submitForm() async {
    if (_apiEndpoint.isEmpty) {
      _showFlushbar(context, 'Cannot submit: API endpoint not configured.', Colors.redAccent);
      return;
    }

    if (_formKey.currentState!.validate()) {
      _formKey.currentState!.save();

      try {
        final response = await http.post(
          Uri.parse(_apiEndpoint),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'name': name,
            'email': email,
            'phone': phone,
            'reason': reason,
            'city': city,
            'vehicleType': vehicleType,
            'nric': nric,
            'vehicleNumberPlate': vehicleNumberPlate,
          }),
        );

        if (!mounted) return;

        final responseData = jsonDecode(response.body);

        if (responseData['status'] == 'success') {
          // FIX: Await the flushbar before popping
          await _showFlushbar(context, 'Application submitted successfully', Colors.green);
          if (mounted) {
            Navigator.pop(context);
          }
        } else {
          _showFlushbar(context, 'Submission failed: ${responseData['message']}', Colors.redAccent);
        }
      } catch (e) {
        if (mounted) {
          _showFlushbar(context, 'Failed to submit application: $e', Colors.redAccent);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
    return Scaffold(
      appBar: AppBar(
          title: const Text("Apply as Rider"),
          backgroundColor: const Color(0xFF5A8F7B),
          foregroundColor: Colors.white,
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text("Apply as Rider"),
        backgroundColor: const Color(0xFF5A8F7B),
        foregroundColor: Colors.white,
      ),
      backgroundColor: Colors.white,
      body: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Form(
          key: _formKey,
          child: ListView(
            children: [
              const SizedBox(height: 20),
              TextFormField(
                decoration: const InputDecoration(
                  labelText: 'Full Name (as per NRIC)',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.person),
                ),
                onSaved: (value) => name = value!,
                validator: (value) =>
                value!.isEmpty ? 'Please enter your full name' : null,
              ),
              const SizedBox(height: 20),
              TextFormField(
                decoration: const InputDecoration(
                  labelText: 'NRIC Number (e.g., YYMMDD-XX-XXXX or YYMMDDXXXXXX)',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.badge),
                ),
                keyboardType: TextInputType.text, // Use text to allow hyphens
                inputFormatters: [nricInputFormatter],
                onSaved: (value) => nric = value!,
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Please enter your NRIC number';
                  }
                  // Basic NRIC format validation (allows 12 digits or YYMMDD-XX-XXXX format)
                  final nricNoHyphen = value.replaceAll('-', '');
                  if (nricNoHyphen.length != 12 || !RegExp(r'^[0-9]{12}$').hasMatch(nricNoHyphen)) {
                    if (!RegExp(r'^\d{6}-\d{2}-\d{4}$').hasMatch(value) && !RegExp(r'^\d{12}$').hasMatch(value)) {
                      return 'Invalid NRIC format (e.g., 900101-01-1234 or 900101011234)';
                    }
                  }
                  return null;
                },
              ),
              const SizedBox(height: 20),
              TextFormField(
                  decoration: const InputDecoration(
                    labelText: 'Phone Number (e.g., 0123456789)',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.phone),
                  ),
                  keyboardType: TextInputType.phone,
                  onSaved: (value) => phone = value!,
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Please enter your phone number';
                    }
                    if (!RegExp(r'^[0-9]{10,12}$').hasMatch(value)) { // Basic Malaysian phone format
                      return 'Enter a valid Malaysian phone number (10-12 digits)';
                    }
                    return null;
                  }
              ),
              const SizedBox(height: 20),
              TextFormField(
                  decoration: const InputDecoration(
                    labelText: 'Email Address',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.email),
                  ),
                  keyboardType: TextInputType.emailAddress,
                  onSaved: (value) => email = value!,
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Please enter your email';
                    }
                    if (!RegExp(r"^[a-zA-Z0-9.a-zA-Z0-9.!#$%&'*+-/=?^_`{|}~]+@[a-zA-Z0-9]+\.[a-zA-Z]+").hasMatch(value)) {
                      return 'Enter a valid email address';
                    }
                    return null;
                  }
              ),
              const SizedBox(height: 20),
              DropdownButtonFormField<String>(
                value: city.isEmpty ? null : city,
                decoration: const InputDecoration(
                  labelText: 'City (Current Location in Malaysia)',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.location_city),
                ),
                items: cities.map((String cityItem) {
                  return DropdownMenuItem<String>(
                    value: cityItem,
                    child: Text(cityItem),
                  );
                }).toList(),
                onChanged: (value) {
                  setState(() {
                    city = value!;
                  });
                },
                validator: (value) => value == null || value.isEmpty
                    ? 'Please select your city'
                    : null,
              ),
              const SizedBox(height: 20),
              DropdownButtonFormField<String>(
                value: vehicleType.isEmpty ? null : vehicleType,
                decoration: const InputDecoration(
                  labelText: 'Primary Vehicle Type',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.directions_car),
                ),
                items: vehicleTypes.map((String type) {
                  return DropdownMenuItem<String>(
                    value: type,
                    child: Text(type),
                  );
                }).toList(),
                onChanged: (value) {
                  setState(() {
                    vehicleType = value!;
                  });
                },
                validator: (value) => value == null || value.isEmpty
                    ? 'Please select your vehicle type'
                    : null,
              ),
              const SizedBox(height: 20),
              TextFormField(
                decoration: const InputDecoration(
                  labelText: 'Vehicle Number Plate',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.pin), // Example icon
                ),
                onSaved: (value) => vehicleNumberPlate = value!.toUpperCase(), // Store as uppercase
                validator: (value) =>
                value!.isEmpty ? 'Please enter your vehicle number plate' : null,
              ),
              const SizedBox(height: 20),
              TextFormField(
                decoration: const InputDecoration(
                  labelText: 'Why do you want to be a rider?',
                  hintText: 'Briefly explain your motivation.',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.question_answer),
                ),
                maxLines: 3,
                onSaved: (value) => reason = value!,
                validator: (value) => value!.isEmpty
                    ? 'Please tell us why you want to be a rider'
                    : null,
              ),
              const SizedBox(height: 30),
              ElevatedButton(
                onPressed: _submitForm,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF5A8F7B),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text('Submit Application',
                    style: TextStyle(fontSize: 18)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}