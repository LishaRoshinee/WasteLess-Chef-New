// lib/foodbank/fb_manage_donations_screen.dart
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart'; // For date formatting
import 'package:waste_less_chef/foodbank/foodbank_session_manager.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:another_flushbar/flushbar.dart'; // Import for Flushbar
import 'fb_track_delivery_screen.dart'; // IMPORT THE TRACKING SCREEN

class FoodbankManageDonationsScreen extends StatefulWidget {
  const FoodbankManageDonationsScreen({super.key});

  @override
  State<FoodbankManageDonationsScreen> createState() =>
      _FoodbankManageDonationsScreenState();
}

class _FoodbankManageDonationsScreenState
    extends State<FoodbankManageDonationsScreen> {
  List<Map<String, dynamic>> _donations = [];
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
  static const Color pendingStatusColor = Colors.orangeAccent;
  static const Color confirmedStatusColor = Colors.blueAccent;
  static const Color inProgressStatusColor = Colors.teal;


  @override
  void initState() {
    super.initState();
    _initializeAndFetchDonations();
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

  Future<void> _initializeAndFetchDonations() async {
    await _loadConfig();
    _foodbankId = await FoodbankSessionManager.getFoodbankId();
    if (mounted && _foodbankId != null && _baseAppUrl.isNotEmpty) {
      _fetchDonations();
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
        print("FBManageDonationsScreen: Error loading .env file: $e");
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
        print("FBManageDonationsScreen: Server IP not configured.");
      }
    }
  }

  Future<void> _fetchDonations() async {
    if (_foodbankId == null || _baseAppUrl.isEmpty || !mounted) return;

    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    String apiUrl =
        '${_baseAppUrl}foodbank/get_foodbank_donations.php?foodbank_id=$_foodbankId';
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
            _donations = List<Map<String, dynamic>>.from(data['donations']);
            _isLoading = false;
          });
        } else {
          setState(() {
            _isLoading = false;
            _errorMessage = data['message'] ?? 'Failed to load donations.';
            _donations = [];
          });
        }
      } else {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Error: ${response.statusCode}. Failed to fetch donations.';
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

  Widget _buildDonationStatusChip(String? donationStatus, String? matchStatus) {
    String statusText = "Unknown";
    Color chipColor = Colors.grey;
    IconData statusIcon = Icons.help_outline;

    if (matchStatus != null && matchStatus.isNotEmpty) {
      switch (matchStatus.toLowerCase()) {
        case 'accepted':
          statusText = "Rider Assigned";
          chipColor = confirmedStatusColor;
          statusIcon = Icons.two_wheeler_outlined;
          break;
        case 'pickedup':
          statusText = "En Route";
          chipColor = inProgressStatusColor;
          statusIcon = Icons.local_shipping_outlined;
          break;
        case 'delivered': // Added for completeness
          statusText = "Delivered by Rider";
          chipColor = Colors.green.shade600;
          statusIcon = Icons.task_alt_outlined;
          break;
        default:
          statusText = "Rider: $matchStatus";
          chipColor = Colors.blueGrey;
          statusIcon = Icons.sync_alt_outlined;
      }
    } else if (donationStatus != null) {
      switch (donationStatus.toLowerCase()) {
        case 'pending':
          statusText = "Pending Review";
          chipColor = pendingStatusColor;
          statusIcon = Icons.hourglass_empty_outlined;
          break;
        case 'confirmedbyfoodbank':
          statusText = "Awaiting Rider"; // Changed for clarity
          chipColor = confirmedStatusColor;
          statusIcon = Icons.check_circle_outline_outlined;
          break;
        case 'inprogress':
          statusText = "Delivery In Progress";
          chipColor = inProgressStatusColor;
          statusIcon = Icons.local_shipping_outlined;
          break;
        case 'completed': // Donation marked completed by foodbank or after rider delivery
          statusText = "Completed";
          chipColor = Colors.green.shade600;
          statusIcon = Icons.task_alt_outlined;
          break;
        default:
          statusText = donationStatus;
          chipColor = Colors.grey.shade600;
      }
    }

    return Chip(
      avatar: Icon(statusIcon, color: Colors.white, size: 16),
      label: Text(statusText, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w500)),
      backgroundColor: chipColor,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
  }

  // MODIFIED: Navigate to FbTrackDeliveryScreen
  void _navigateToTrackOrDetailsScreen(Map<String, dynamic> donation) {
    if (_baseAppUrl.isEmpty || _baseServerUrl.isEmpty) {
      _showFlushbar(context, "Application configuration error. Cannot track delivery.", Colors.redAccent);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => FbTrackDeliveryScreen(
          initialDonationDetails: donation, // Pass the full donation map
          baseAppUrl: _baseAppUrl,
          baseServerUrl: _baseServerUrl,
        ),
      ),
    ).then((_){
      // Optional: Refresh the list of donations when returning from tracking screen
      _fetchDonations();
    });
  }


  // MODIFIED: _confirmDonation for the new workflow
  Future<void> _confirmDonation(Map<String, dynamic> donation) async {
    if (_foodbankId == null || _baseAppUrl.isEmpty || !mounted) return;

    bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Confirm Donation Availability'),
          content: Text('Are you sure you want to confirm Donation ID D${donation['DonationID']}? This will make it visible and available for riders to accept.'),
          actions: <Widget>[
            TextButton(
              child: const Text('Cancel'),
              onPressed: () => Navigator.of(context).pop(false),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: primaryColor),
              child: const Text('Confirm & Notify Riders', style: TextStyle(color: Colors.white)),
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      setState(() => _isLoading = true);

      String apiUrl = '${_baseAppUrl}foodbank/update_donation_status.php';
      try {
        final response = await http.post(
          Uri.parse(apiUrl),
          body: {
            'foodbank_id': _foodbankId.toString(),
            'donation_id': donation['DonationID'].toString(),
            'new_status': 'ConfirmedByFoodbank', // This status makes it available to riders
          },
        ).timeout(const Duration(seconds: 15));

        if (!mounted) return;

        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          if (data['success'] == true) {
            _showFlushbar(context, 'Donation D${donation['DonationID']} confirmed and is now available for riders.', Colors.green);
            _fetchDonations();
          } else {
            _showFlushbar(context, 'Failed to confirm: ${data['message'] ?? 'Unknown error'}', Colors.redAccent);
          }
        } else {
          _showFlushbar(context, 'Error confirming donation: Server ${response.statusCode}', Colors.redAccent);
        }
      } catch (e) {
        if (!mounted) return;
        _showFlushbar(context, 'An error occurred: ${e.toString()}', Colors.redAccent);
      } finally {
        if (mounted) setState(() => _isLoading = false);
      }
    }
  }


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: primaryColor))
          : _errorMessage.isNotEmpty
          ? _buildErrorState()
          : _donations.isEmpty
          ? _buildEmptyState()
          : RefreshIndicator(
        onRefresh: _fetchDonations,
        color: primaryColor,
        child: ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 16.0),
          itemCount: _donations.length,
          itemBuilder: (context, index) {
            final donation = _donations[index];
            final donatorImage = _getFullImageUrl(donation['DonatorProfileImage']?.toString());
            DateTime? donationDateTime = donation['DonationDate'] != null
                ? DateTime.tryParse(donation['DonationDate'])?.toLocal()
                : null;

            return Card(
              elevation: 2.5,
              margin: const EdgeInsets.only(bottom: 16.0),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              color: cardBackgroundColor,
              child: InkWell(
                // MODIFIED: Main tap action for the card now navigates to track/details screen
                onTap: () => _navigateToTrackOrDetailsScreen(donation),
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          CircleAvatar(
                            radius: 26,
                            backgroundColor: Colors.grey[200],
                            backgroundImage: donatorImage != null ? NetworkImage(donatorImage) : null,
                            child: donatorImage == null
                                ? Icon(Icons.person_outline, size: 28, color: Colors.grey[500])
                                : null,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  donation['DonatorUsername'] ?? 'Anonymous Donor',
                                  style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: textColorPrimary),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  "Donation ID: D${donation['DonationID']}",
                                  style: TextStyle(fontSize: 12, color: textColorSecondary),
                                ),
                                if (donationDateTime != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4.0),
                                    child: Text(
                                      "Scheduled: ${DateFormat('MMM dd, hh:mm a').format(donationDateTime)}",
                                      style: TextStyle(fontSize: 12.5, color: accentColor, fontWeight: FontWeight.w500),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          _buildDonationStatusChip(donation['DonationStatus']?.toString(), donation['MatchStatus']?.toString()),
                        ],
                      ),
                      const Divider(height: 24, thickness: 0.8),
                      _buildInfoRow(
                          Icons.location_on_outlined,
                          "Pickup Location:",
                          donation['Pickup_Location'] ?? 'Not specified',
                          primaryColor.withOpacity(0.8)
                      ),
                      _buildInfoRow(
                          Icons.shopping_bag_outlined,
                          "Quantity:",
                          "${donation['Quantity'] ?? 0} items",
                          primaryColor.withOpacity(0.8)
                      ),
                      if (donation['Description'] != null && donation['Description'].toString().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8.0),
                          child: Text(
                            "Notes: ${donation['Description']}",
                            style: TextStyle(fontSize: 13, fontStyle: FontStyle.italic, color: textColorSecondary.withOpacity(0.9)),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          // "View Details" button now also navigates to the track screen
                          TextButton.icon(
                            icon: const Icon(Icons.route_outlined, size: 18), // Changed icon
                            label: const Text("Track/Manage"), // Changed label
                            style: TextButton.styleFrom(foregroundColor: accentColor),
                            onPressed: () => _navigateToTrackOrDetailsScreen(donation), // MODIFIED
                          ),
                          const SizedBox(width: 8),
                          // "Confirm" button shown only if DonationStatus is 'Pending'
                          if (donation['DonationStatus'] == 'Pending')
                            ElevatedButton.icon(
                              icon: const Icon(Icons.check_circle_outline, size: 18, color: Colors.white),
                              label: const Text("Confirm", style: TextStyle(color: Colors.white)),
                              style: ElevatedButton.styleFrom(
                                  backgroundColor: primaryColor,
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))
                              ),
                              onPressed: () => _confirmDonation(donation),
                            ),
                        ],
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
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: iconColor),
          const SizedBox(width: 10),
          Text('$label ', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: textColorSecondary)),
          Expanded(child: Text(value, style: TextStyle(fontSize: 13.5, color: textColorPrimary.withOpacity(0.9)))),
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
            Icon(Icons.inbox_outlined, size: 70, color: Colors.grey[400]),
            const SizedBox(height: 20),
            const Text(
              'No Donations to Manage',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: textColorPrimary),
            ),
            const SizedBox(height: 8),
            Text(
              'When new donations are assigned or pending review, they will appear here.',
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
              onPressed: _fetchDonations,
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
              onPressed: _fetchDonations,
            )
          ],
        ),
      ),
    );
  }
}