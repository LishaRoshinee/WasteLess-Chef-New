//rider_history.dart
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:intl/intl.dart'; // For date formatting
import 'package:waste_less_chef/rider/rider_session_manager.dart';
// import 'package:waste_less_chef/rider/rider_delivery_details_screen.dart'; // Assuming you might have a details screen

class RiderHistoryScreen extends StatefulWidget {
  const RiderHistoryScreen({super.key});

  @override
  _RiderHistoryScreenState createState() => _RiderHistoryScreenState();
}

class _RiderHistoryScreenState extends State<RiderHistoryScreen> {
  List<Map<String, dynamic>> _deliveryHistory = [];
  bool _isLoading = true;
  String _errorMessage = '';
  String _baseApiUrl = '';

  @override
  void initState() {
    super.initState();
    _initializeAndFetchHistory();
  }

  Future<void> _initializeAndFetchHistory() async {
    if (!mounted) return;
    setState(() => _isLoading = true);

    bool envLoaded = await _loadEnvVariables();
    if (!envLoaded) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Failed to load environment configuration.';
        });
      }
      return;
    }
    await _fetchDeliveryHistory();
  }

  Future<bool> _loadEnvVariables() async {
    try {
      await dotenv.load(fileName: ".env");
      final env = dotenv.env['ENVIRONMENT'];
      final serverIp = env == 'dev'
          ? dotenv.env['DB_HOST_EMU']
          : dotenv.env['DB_HOST_IP'];

      if (serverIp != null && serverIp.isNotEmpty) {
        _baseApiUrl = 'http://$serverIp/waste_less_chef';
        return true;
      } else {
        _errorMessage = 'API server configuration is missing.';
        return false;
      }
    } catch (e) {
      _errorMessage = 'Error loading environment: $e';
      return false;
    }
  }

  Future<void> _fetchDeliveryHistory() async {
    if (!mounted) return;
    if (_baseApiUrl.isEmpty) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'API URL not configured. Cannot fetch history.';
      });
      return;
    }

    final riderId = await RiderSessionManager.getRiderId();
    if (riderId == null) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'Rider not logged in.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    try {
      final response = await http.post(
        Uri.parse('$_baseApiUrl/rider/get_rider_delivery_history.php'),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({'rider_id': riderId.toString()}),
      ).timeout(const Duration(seconds: 20));

      if (!mounted) return;

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['success'] && data['history'] != null) {
          setState(() {
            _deliveryHistory = List<Map<String, dynamic>>.from(data['history']);
            _isLoading = false;
          });
        } else {
          setState(() {
            _isLoading = false;
            _errorMessage = data['message'] ?? 'No delivery history found or failed to load.';
            _deliveryHistory = []; // Ensure list is empty on error or no data
          });
        }
      } else {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Server error: ${response.statusCode}. ${response.reasonPhrase}';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Failed to fetch delivery history: $e';
      });
    }
  }

  String _formatDateTime(String? dateTimeString) {
    if (dateTimeString == null || dateTimeString.isEmpty) {
      return 'N/A';
    }
    try {
      final dateTime = DateTime.parse(dateTimeString);
      return DateFormat('MMM d, yyyy \'at\' h:mm a').format(dateTime);
    } catch (e) {
      return dateTimeString; // Return original if parsing fails
    }
  }


  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
// NEW CODE
      backgroundColor: Colors.white, // Changed background color to white
      body: RefreshIndicator(
        onRefresh: _fetchDeliveryHistory,
        color: theme.primaryColor,
        child: _buildBody(theme),
      ),
    );
  }

  Widget _buildBody(ThemeData theme) {
    if (_isLoading) {
      return Center(child: CircularProgressIndicator(color: theme.primaryColor));
    }

    if (_errorMessage.isNotEmpty && _deliveryHistory.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.error_outline, color: Colors.red, size: 50),
              const SizedBox(height: 10),
              Text(
                _errorMessage,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16, color: Colors.redAccent),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: _initializeAndFetchHistory,
                style: ElevatedButton.styleFrom(backgroundColor: theme.primaryColor),
                child: const Text('Try Again', style: TextStyle(color: Colors.white)),
              )
            ],
          ),
        ),
      );
    }

    if (_deliveryHistory.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.history_toggle_off_outlined, color: Colors.grey[400], size: 70),
              const SizedBox(height: 15),
              Text(
                'No delivery history found.',
                style: TextStyle(fontSize: 18, color: Colors.grey[600]),
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: _fetchDeliveryHistory,
                icon: const Icon(Icons.refresh, color: Colors.white),
                label: const Text('Refresh', style: TextStyle(color: Colors.white)),
                style: ElevatedButton.styleFrom(backgroundColor: theme.primaryColor),
              )
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(10.0),
      itemCount: _deliveryHistory.length,
      itemBuilder: (context, index) {
        final delivery = _deliveryHistory[index];
        final foodBankName = delivery['food_bank_name'] ?? 'Food Bank N/A';
        final userName = delivery['user_name'] ?? 'Donor N/A';
        final status = delivery['MatchStatus'] ?? 'Status N/A';
        final deliveryTime = _formatDateTime(delivery['ActualDeliveryTime']);
        final pickupTime = _formatDateTime(delivery['ActualPickupTime']);

        IconData statusIcon;
        Color statusColor;

        switch (status.toLowerCase()) {
          case 'delivered':
            statusIcon = Icons.check_circle_outline;
            statusColor = Colors.green.shade600;
            break;
          case 'pickedup':
            statusIcon = Icons.local_shipping_outlined;
            statusColor = Colors.orange.shade700;
            break;
          case 'cancelledbyrider':
          case 'cancelledbyuser': // Assuming you might have this status
          case 'cancelledbyfoodbank':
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
            // onTap: () {
            //   // Navigate to a detailed delivery screen if you have one
            //   // Navigator.push(context, MaterialPageRoute(builder: (context) => RiderDeliveryDetailsScreen(deliveryId: delivery['MatchID'])));
            //   ScaffoldMessenger.of(context).showSnackBar(
            //     SnackBar(content: Text('Tapped on MatchID: ${delivery['MatchID']}')),
            //   );
            // },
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
                          'Donation from: $userName',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: theme.primaryColorDark),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        '#${delivery['MatchID']}',
                        style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(Icons.storefront_outlined, size: 18, color: Colors.grey[700]),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'To: $foodBankName',
                          style: TextStyle(fontSize: 14, color: Colors.grey[800]),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(statusIcon, size: 18, color: statusColor),
                      const SizedBox(width: 8),
                      Text(
                        status,
                        style: TextStyle(fontSize: 14, color: statusColor, fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                  const Divider(height: 20, thickness: 0.5),
                  if (status.toLowerCase() == 'delivered')
                    _buildInfoRow(Icons.event_available_outlined, 'Delivered:', deliveryTime, theme)
                  else if (status.toLowerCase() == 'pickedup')
                    _buildInfoRow(Icons.takeout_dining_outlined, 'Picked Up:', pickupTime, theme),

                  if (status.toLowerCase() != 'delivered' && status.toLowerCase() != 'pickedup' && delivery['ScheduledPickupTime'] != null)
                    _buildInfoRow(Icons.schedule_outlined, 'Scheduled Pickup:', _formatDateTime(delivery['ScheduledPickupTime']), theme),

                  // You can add more details here if needed, like pickup/dropoff locations from delivery['PickupLocation']
                  // const SizedBox(height: 5),
                  // _buildInfoRow(Icons.pin_drop_outlined, 'Pickup:', delivery['PickupLocation'] ?? 'N/A', theme),
                  // _buildInfoRow(Icons.pin_drop_outlined, 'Drop-off:', delivery['DropOffLocation'] ?? 'N/A', theme),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value, ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.0),
      child: Row(
        children: [
          Icon(icon, size: 16, color: Colors.grey[600]),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(fontSize: 13, color: Colors.grey[700], fontWeight: FontWeight.w500),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              value,
              style: TextStyle(fontSize: 13, color: Colors.grey[850]),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}