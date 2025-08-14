// user_donation_history_screen.dart
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
// CORRECTED: Import your actual session manager file. Adjust path if needed.
import 'package:waste_less_chef/session_manager.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

class UserDonationHistoryScreen extends StatefulWidget {
  const UserDonationHistoryScreen({super.key});

  @override
  State<UserDonationHistoryScreen> createState() =>
      _UserDonationHistoryScreenState();
}

class _UserDonationHistoryScreenState extends State<UserDonationHistoryScreen> {
  List<Map<String, dynamic>> _historyDonations = [];
  bool _isLoading = true;
  String _errorMessage = '';
  String _baseAppUrl = '';
  String _baseServerUrl = '';
  String? _userId;

  // Consistent Theme Colors
  static const Color primaryColor = Color(0xFF5A8F7B);
  static const Color accentColor = Color(0xFF4A7C6A);

  @override
  void initState() {
    super.initState();
    _initializeAndFetchHistory();
  }

  Future<void> _initializeAndFetchHistory() async {
    await _loadConfig();
    _userId = SessionManager.getUserId();

    if (mounted && _userId != null && _baseAppUrl.isNotEmpty) {
      await _fetchHistory();
    } else {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = _userId == null
              ? "User not logged in."
              : "App configuration error.";
        });
      }
    }
  }

  Future<void> _loadConfig() async {
    if (!dotenv.isInitialized) {
      try {
        await dotenv.load(fileName: ".env");
      } catch (e) {
        print("UserHistoryScreen: Error loading .env file: $e");
      }
    }
    if (dotenv.isInitialized) {
      final env = dotenv.env['ENVIRONMENT'];
      final serverIp =
      env == 'dev' ? dotenv.env['DB_HOST_EMU'] : dotenv.env['DB_HOST_IP'];
      if (serverIp != null && serverIp.isNotEmpty) {
        if (mounted) {
          _baseServerUrl = 'http://$serverIp';
          _baseAppUrl = '$_baseServerUrl/waste_less_chef/';
        }
      } else {
        print("UserHistoryScreen: Server IP not configured.");
      }
    }
  }

  Future<void> _fetchHistory() async {
    if (_userId == null || _baseAppUrl.isEmpty || !mounted) return;

    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    String apiUrl = '${_baseAppUrl}user/get_user_history.php?user_id=$_userId';
    try {
      final response = await http.get(Uri.parse(apiUrl)).timeout(const Duration(seconds: 20));

      if (!mounted) return;

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['success'] == true && data['donations'] != null) {
          setState(() {
            _historyDonations = List<Map<String, dynamic>>.from(data['donations']);
            _isLoading = false;
          });
        } else {
          setState(() {
            _isLoading = false;
            _errorMessage = data['message'] ?? 'Failed to load history.';
            _historyDonations = [];
          });
        }
      } else {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Server error: ${response.statusCode}.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'An error occurred: ${e.toString()}';
      });
    }
  }

  String _formatDateTime(String? dateTimeString) {
    if (dateTimeString == null || dateTimeString.isEmpty) return 'N/A';
    try {
      final dateTime = DateTime.parse(dateTimeString).toLocal();
      return DateFormat('MMM d, yyyy \'at\' h:mm a').format(dateTime);
    } catch (e) {
      return dateTimeString;
    }
  }

  // REMOVED: The _navigateToDetailsScreen method is no longer needed.

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // CHANGED: AppBar design is now consistent with the rider's theme.
      appBar: AppBar(
        title: const Text('My Donation History', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        backgroundColor: primaryColor,
        iconTheme: const IconThemeData(color: Colors.white), // Ensures back button is white
        elevation: 1,
      ),
      backgroundColor: Colors.white,
      body: RefreshIndicator(
        onRefresh: _fetchHistory,
        color: primaryColor,
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator(color: primaryColor));
    }

    if (_errorMessage.isNotEmpty && _historyDonations.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, color: Colors.red, size: 50),
              const SizedBox(height: 10),
              Text(
                _errorMessage,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16, color: Colors.redAccent),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: _initializeAndFetchHistory,
                style: ElevatedButton.styleFrom(backgroundColor: primaryColor),
                child: const Text('Try Again', style: TextStyle(color: Colors.white)),
              )
            ],
          ),
        ),
      );
    }

    if (_historyDonations.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.history_toggle_off_outlined, color: Colors.grey[400], size: 70),
              const SizedBox(height: 15),
              Text(
                'No donation history found.',
                style: TextStyle(fontSize: 18, color: Colors.grey[600]),
              ),
              const SizedBox(height: 8),
              Text(
                'Your past donations will appear here.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: Colors.grey[500]),
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: _fetchHistory,
                icon: const Icon(Icons.refresh, color: Colors.white),
                label: const Text('Refresh', style: TextStyle(color: Colors.white)),
                style: ElevatedButton.styleFrom(backgroundColor: primaryColor),
              )
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(10.0),
      itemCount: _historyDonations.length,
      itemBuilder: (context, index) {
        final donation = _historyDonations[index];
        final foodBankName = donation['FoodbankName'] ?? 'Food Bank N/A';
        final donationStatus = donation['DonationStatus']?.toString() ?? 'Unknown';
        final matchStatus = donation['MatchStatus']?.toString() ?? '';

        String finalEffectiveStatus = donationStatus;
        if (matchStatus.isNotEmpty) {
          if (matchStatus.toLowerCase() == 'delivered') finalEffectiveStatus = 'Delivered';
          if (matchStatus.toLowerCase().contains('cancel')) finalEffectiveStatus = 'Cancelled';
        }
        if (donationStatus.toLowerCase() == 'completed') {
          finalEffectiveStatus = 'Completed';
        }

        IconData statusIcon;
        Color statusColor;

        switch (finalEffectiveStatus.toLowerCase()) {
          case 'completed':
          case 'delivered':
            statusIcon = Icons.check_circle_outline;
            statusColor = Colors.green.shade600;
            break;
          case 'cancelledbyfoodbank':
          case 'cancelledbyrider':
          case 'cancelledbydonor':
          case 'cancelled':
            statusIcon = Icons.cancel_outlined;
            statusColor = Colors.red.shade600;
            break;
          default:
            statusIcon = Icons.hourglass_empty_outlined;
            statusColor = Colors.grey.shade600;
        }

        return Card(
          elevation: 2.0,
          margin: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 5.0),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.0)),
          child: InkWell(
            borderRadius: BorderRadius.circular(12.0),
            // REMOVED: onTap is set to null to disable the action.
            onTap: null,
            child: Padding(
              padding: const EdgeInsets.all(15.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'Donated to: $foodBankName',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: primaryColor.withGreen(100)),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        '#D${donation['DonationID']}',
                        style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(statusIcon, size: 18, color: statusColor),
                      const SizedBox(width: 8),
                      Text(
                        finalEffectiveStatus,
                        style: TextStyle(fontSize: 14, color: statusColor, fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                  const Divider(height: 20, thickness: 0.5),
                  _buildInfoRow(
                    Icons.shopping_bag_outlined,
                    'Quantity:',
                    '${donation['Quantity'] ?? 0} items',
                  ),
                  _buildInfoRow(
                    Icons.event_available_outlined,
                    'Date:',
                    _formatDateTime(donation['ActualDeliveryTime'] ?? donation['UpdatedAt']),
                  ),
                  _buildInfoRow(
                    Icons.pin_drop_outlined,
                    'Pickup From:',
                    '${donation['Pickup_Location'] ?? 'N/A'}',
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: Colors.grey[600]),
          const SizedBox(width: 10),
          Text(
            label,
            style: TextStyle(fontSize: 13.5, color: Colors.grey[700], fontWeight: FontWeight.w500),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              value,
              style: TextStyle(fontSize: 13.5, color: Colors.grey[850]),
              overflow: TextOverflow.ellipsis,
              maxLines: 2,
            ),
          ),
        ],
      ),
    );
  }
}