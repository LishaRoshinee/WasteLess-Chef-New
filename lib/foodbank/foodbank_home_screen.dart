// foodbank_home_screen.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:waste_less_chef/foodbank/fb_wallet_screen.dart';
import 'package:waste_less_chef/foodbank/foodbank_session_manager.dart';
import 'package:waste_less_chef/choose.dart';
import 'package:waste_less_chef/foodbank/fb_update_profile.dart';

import 'foodbank_bottom_navigation_bar.dart';
import 'fb_dashboard_content_screen.dart';
import 'fb_manage_donations_screen.dart';
import 'fb_view_history_screen.dart';
import 'fb_food_requests_screen.dart';

class FoodbankHomeScreen extends StatefulWidget {
  const FoodbankHomeScreen({super.key});

  @override
  State<FoodbankHomeScreen> createState() => _FoodbankHomeScreenState();
}

class _FoodbankHomeScreenState extends State<FoodbankHomeScreen> {
  String? _foodbankName;
  String? _email;
  int? _foodbankId;
  bool _isLoading = true;
  String _baseAppUrl = ''; // Will be initialized in _loadFoodbankDataAndConfig

  int _currentIndex = 0;

  static const Color primaryColor = Color(0xFF5A8F7B);
  static const Color textColorPrimary = Colors.black87;
  static const Color textColorSecondary = Colors.black54;

  @override
  void initState() {
    super.initState();
    _loadFoodbankDataAndConfig();
  }

  Future<void> _loadFoodbankDataAndConfig() async {
    if (mounted) setState(() { _isLoading = true; });

    _foodbankId = await FoodbankSessionManager.getFoodbankId();
    _foodbankName = await FoodbankSessionManager.getName();
    _email = await FoodbankSessionManager.getEmail();

    try {
      if (!dotenv.isInitialized) {
        await dotenv.load(fileName: ".env");
      }

      final env = dotenv.env['ENVIRONMENT'];
      final serverIp = env == 'dev' ? dotenv.env['DB_HOST_EMU'] : dotenv.env['DB_HOST_IP'];

      if (serverIp != null && serverIp.isNotEmpty) {
        // *** THIS IS THE LINE TO CHECK ***
        // Ensure this matches your project's subfolder on the server.
        // If your project is directly in the htdocs folder, it should be just '/'
        _baseAppUrl = 'http://$serverIp/waste_less_chef/';

        // --- ADDED FOR DEBUGGING ---
        print("---------- APP CONFIGURATION ----------");
        print("Environment: $env");
        print("Server IP: $serverIp");
        print("Base App URL set to: $_baseAppUrl");
        print("------------------------------------");
        // ---------------------------

      } else {
        print("CRITICAL: Server IP not found in .env. App cannot function.");
        _baseAppUrl = ''; // Ensure it's empty on failure
      }
    } catch (e) {
      print("CRITICAL: Error loading .env file: $e. App cannot function.");
      _baseAppUrl = '';
    }

    if (mounted) {
      setState(() {
        // Stop loading even if there was a config error
        _isLoading = false;
      });
    }
  }


  Future<void> _logout() async {
    bool? confirmLogout = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15.0)),
          title: const Text('Confirm Logout', style: TextStyle(fontWeight: FontWeight.bold, color: textColorPrimary)),
          content: const Text('Are you sure you want to log out?', style: TextStyle(color: textColorSecondary)),
          actions: <Widget>[
            TextButton(
                child: Text('Cancel', style: TextStyle(color: textColorSecondary, fontWeight: FontWeight.w500)),
                onPressed: () => Navigator.of(context).pop(false)
            ),
            ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red.shade600,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8.0))
                ),
                child: const Text('Logout', style: TextStyle(fontWeight: FontWeight.bold)),
                onPressed: () => Navigator.of(context).pop(true)
            ),
          ],
        );
      },
    );
    if (confirmLogout == true) {
      await FoodbankSessionManager.clearSession();
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (context) => const ChooseScreen()), (Route<dynamic> route) => false);
    }
  }

  // --- CORRECTED & SAFER ---
  List<Widget> _buildScreens() {
    return [
      FoodbankDashboardContentScreen(foodbankName: _foodbankName, email: _email),
      const FoodbankManageDonationsScreen(),
      const FoodbankViewHistoryScreen(),
      // The risky '!' has been removed. The screen will receive the nullable int?
      // The isLoading flag in the body prevents this from being shown until _foodbankId is loaded.
      FbWalletScreen(foodbankId: _foodbankId, baseAppUrl: _baseAppUrl),
      FbFoodRequestsScreen(foodbankId: _foodbankId, baseAppUrl: _baseAppUrl),
      FoodbankProfileScreen(),
    ];
  }

  String _getAppBarTitle(int index) {
    switch (index) {
      case 0: return 'Dashboard';
      case 1: return 'Manage Donations';
      case 2: return 'View History';
      case 3: return 'My Wallet';
      case 4: return 'Food Requests';
      case 5: return 'My Profile';
      default: return 'Foodbank';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_getAppBarTitle(_currentIndex), style: const TextStyle(fontWeight: FontWeight.w600, color: Colors.white)),
        backgroundColor: primaryColor,
        elevation: 1.0,
        automaticallyImplyLeading: false,
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout_outlined, size: 26, color: Colors.white),
            tooltip: 'Logout',
            onPressed: _logout,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: primaryColor))
          : (_baseAppUrl.isEmpty || _foodbankId == null)
      // Show an error if config failed, preventing a crash.
          ? const Center(
        child: Padding(
          padding: EdgeInsets.all(16.0),
          child: Text(
            'Could not load app configuration. Please check your .env file and network connection.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.red, fontSize: 16),
          ),
        ),
      )
      // Only build the main UI if config is loaded and successful.
          : IndexedStack(
        index: _currentIndex,
        children: _buildScreens(),
      ),
      bottomNavigationBar: _isLoading || _baseAppUrl.isEmpty
          ? null // Don't show the nav bar if the app isn't ready
          : FoodbankBottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (index) {
          if (mounted) setState(() => _currentIndex = index);
        },
      ),
    );
  }
}