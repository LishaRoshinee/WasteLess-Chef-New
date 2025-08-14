// lib/foodbank/screens/fb_view_history_screen.dart
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:waste_less_chef/foodbank/foodbank_session_manager.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'fb_track_delivery_screen.dart'; // For navigation to details

class FoodbankViewHistoryScreen extends StatefulWidget {
  const FoodbankViewHistoryScreen({super.key});

  @override
  State<FoodbankViewHistoryScreen> createState() =>
      _FoodbankViewHistoryScreenState();
}

class _FoodbankViewHistoryScreenState extends State<FoodbankViewHistoryScreen> {
  List<Map<String, dynamic>> _historyDonations = [];
  bool _isLoading = true;
  String _errorMessage = '';
  String _baseAppUrl = '';
  String _baseServerUrl = '';
  int? _foodbankId;

  static const Color primaryColor = Color(0xFF5A8F7B);
  static const Color accentColor = Color(0xFF4A7C6A);
  static const Color cardBackgroundColor = Colors.white;
  static const Color textColorPrimary = Colors.black87;
  static const Color textColorSecondary = Colors.black54;
  static const Color completedColor = Colors.green;
  static const Color cancelledColor = Colors.redAccent;


  @override
  void initState() {
    super.initState();
    _initializeAndFetchHistory();
  }

  Future<void> _initializeAndFetchHistory() async {
    await _loadConfig();
    _foodbankId = await FoodbankSessionManager.getFoodbankId();
    if (mounted && _foodbankId != null && _baseAppUrl.isNotEmpty) {
      _fetchHistory();
    } else {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = _foodbankId == null
              ? "Foodbank not logged in."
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
        print("FBViewHistoryScreen: Error loading .env file: $e");
      }
    }
    if (dotenv.isInitialized) {
      final env = dotenv.env['ENVIRONMENT'];
      final serverIp = env == 'dev'
          ? dotenv.env['DB_HOST_EMU']
          : dotenv.env['DB_HOST_IP'];
      if (serverIp != null && serverIp.isNotEmpty) {
        if (mounted) {
          _baseServerUrl = 'http://$serverIp';
          _baseAppUrl = '$_baseServerUrl/waste_less_chef/';
        }
      } else {
        print("FBViewHistoryScreen: Server IP not configured.");
      }
    }
  }

  Future<void> _fetchHistory() async {
    if (_foodbankId == null || _baseAppUrl.isEmpty || !mounted) return;

    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    String apiUrl =
        '${_baseAppUrl}foodbank/get_foodbank_history.php?foodbank_id=$_foodbankId';
    try {
      final response =
      await http.get(Uri.parse(apiUrl)).timeout(const Duration(seconds: 20));

      if (!mounted) return;

      if (response.statusCode == 200) {
        final responseBody = response.body;
        if (responseBody.trim().startsWith('<')) {
          setState(() {
            _isLoading = false;
            _errorMessage = 'Server error: Invalid response format.';
          });
          return;
        }
        final data = json.decode(responseBody);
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
          _errorMessage = 'Error: ${response.statusCode}. Failed to fetch history.';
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

  String? _getFullImageUrl(String? relativePath) {
    if (_baseServerUrl.isNotEmpty && relativePath != null && relativePath.isNotEmpty) {
      String path = relativePath;
      if (path.startsWith('/')) path = path.substring(1);
      return '$_baseServerUrl/waste_less_chef/$path';
    }
    return null;
  }

  Widget _buildHistoryStatusChip(String? donationStatus, String? matchStatus) {
    String statusText = "Unknown";
    Color chipColor = Colors.grey.shade400;
    IconData statusIcon = Icons.history_toggle_off_outlined;

    String finalEffectiveStatus = donationStatus ?? "Unknown";
    if (matchStatus != null && matchStatus.isNotEmpty) {
      if (matchStatus.toLowerCase() == 'delivered') finalEffectiveStatus = 'Delivered';
      if (matchStatus.toLowerCase().contains('cancel')) finalEffectiveStatus = 'Cancelled';
    }
    if (donationStatus != null && donationStatus.toLowerCase() == 'completed') {
      finalEffectiveStatus = 'Completed';
    }
    if (donationStatus != null && donationStatus.toLowerCase().contains('cancel')) {
      finalEffectiveStatus = 'Cancelled';
    }


    switch (finalEffectiveStatus.toLowerCase()) {
      case 'completed':
      case 'delivered': // Rider delivered, essentially completed for history
        statusText = "Completed";
        chipColor = completedColor;
        statusIcon = Icons.check_circle_rounded;
        break;
      case 'cancelledbyfoodbank':
      case 'cancelledbyrider':
      case 'cancelledbydonor':
      case 'cancelled':
        statusText = "Cancelled";
        chipColor = cancelledColor;
        statusIcon = Icons.cancel_rounded;
        break;
      default:
        statusText = finalEffectiveStatus; // Show the raw status if not explicitly handled
        chipColor = Colors.blueGrey.shade300;
        statusIcon = Icons.info_outline_rounded;
    }

    return Chip(
      avatar: Icon(statusIcon, color: Colors.white, size: 16),
      label: Text(statusText, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w500)),
      backgroundColor: chipColor,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
  }

  void _navigateToTrackScreen(Map<String, dynamic> donation) {
    if (_baseAppUrl.isEmpty || _baseServerUrl.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Application configuration error.")),
      );
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => FbTrackDeliveryScreen( // Foodbank still uses its track screen for details
          initialDonationDetails: donation,
          baseAppUrl: _baseAppUrl,
          baseServerUrl: _baseServerUrl,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: primaryColor))
          : _errorMessage.isNotEmpty
          ? _buildErrorState()
          : _historyDonations.isEmpty
          ? _buildEmptyState()
          : RefreshIndicator(
        onRefresh: _fetchHistory,
        color: primaryColor,
        child: ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 16.0),
          itemCount: _historyDonations.length,
          itemBuilder: (context, index) {
            final donation = _historyDonations[index];
            final donatorImage = _getFullImageUrl(donation['DonatorProfileImage']?.toString());
            DateTime? donationCompletedTime;
            if (donation['ActualDeliveryTime'] != null) {
              donationCompletedTime = DateTime.tryParse(donation['ActualDeliveryTime'])?.toLocal();
            } else if (donation['DonationStatus'] == 'Completed' && donation['UpdatedAt'] != null) { // Fallback to Donation UpdatedAt if status is Completed
              donationCompletedTime = DateTime.tryParse(donation['UpdatedAt'])?.toLocal();
            } else {
              donationCompletedTime = DateTime.tryParse(donation['DonationCreatedAt'])?.toLocal(); // Fallback to creation
            }


            return Card(
              elevation: 2.0,
              margin: const EdgeInsets.only(bottom: 12.0),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              color: cardBackgroundColor,
              child: InkWell(
                onTap: () => _navigateToTrackScreen(donation), // Navigate to details
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.all(14.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          CircleAvatar(
                            radius: 24,
                            backgroundColor: Colors.grey[200],
                            backgroundImage: donatorImage != null ? NetworkImage(donatorImage) : null,
                            child: donatorImage == null
                                ? Icon(Icons.person_outline, size: 26, color: Colors.grey[500])
                                : null,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  donation['DonatorUsername'] ?? 'Anonymous Donor',
                                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: textColorPrimary),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  "Donation ID: D${donation['DonationID']}",
                                  style: TextStyle(fontSize: 11.5, color: textColorSecondary),
                                ),
                              ],
                            ),
                          ),
                          _buildHistoryStatusChip(donation['DonationStatus']?.toString(), donation['MatchStatus']?.toString()),
                        ],
                      ),
                      const Divider(height: 20, thickness: 0.7),
                      _buildInfoRow(
                          Icons.shopping_bag_outlined,
                          "Quantity:",
                          "${donation['Quantity'] ?? 0} items",
                          accentColor
                      ),
                      if (donationCompletedTime != null)
                        _buildInfoRow(
                            Icons.event_note_outlined,
                            "Completed/Cancelled:",
                            DateFormat('MMM dd, yyyy hh:mm a').format(donationCompletedTime),
                            textColorSecondary
                        ),
                      _buildInfoRow(
                          Icons.location_on_outlined,
                          "From:",
                          donation['Pickup_Location'] ?? 'Not specified',
                          textColorSecondary
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          child: Text("View Summary", style: TextStyle(color: primaryColor, fontWeight: FontWeight.w500)),
                          onPressed: () => _navigateToTrackScreen(donation),
                        ),
                      )
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value, Color iconColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: iconColor.withOpacity(0.8)),
          const SizedBox(width: 8),
          Text('$label ', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: textColorSecondary)),
          Expanded(child: Text(value, style: TextStyle(fontSize: 13, color: textColorPrimary.withOpacity(0.9)))),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.history_toggle_off_outlined, size: 70, color: Colors.grey[400]),
            const SizedBox(height: 20),
            const Text(
              'No Donation History',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: textColorPrimary),
            ),
            const SizedBox(height: 8),
            Text(
              'Completed or cancelled donations will appear here.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: textColorSecondary),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              icon: const Icon(Icons.refresh, color: Colors.white),
              label: const Text('Refresh', style: TextStyle(color: Colors.white)),
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryColor,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              ),
              onPressed: _fetchHistory,
            )
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline_rounded, size: 70, color: Colors.red.shade400),
            const SizedBox(height: 20),
            const Text(
              'Something Went Wrong',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: textColorPrimary),
            ),
            const SizedBox(height: 8),
            Text(
              _errorMessage,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: Colors.red.shade700),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              icon: const Icon(Icons.refresh, color: Colors.white),
              label: const Text('Try Again', style: TextStyle(color: Colors.white)),
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryColor,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              ),
              onPressed: _fetchHistory,
            )
          ],
        ),
      ),
    );
  }
}