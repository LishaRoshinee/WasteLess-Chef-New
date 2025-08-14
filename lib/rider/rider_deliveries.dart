//rider_deliveries.dart
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:intl/intl.dart';
import 'package:waste_less_chef/rider/rider_session_manager.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'rider_delivery_in_progress_screen.dart';

class RiderDeliveriesScreen extends StatefulWidget {
  const RiderDeliveriesScreen({super.key});

  @override
  State<RiderDeliveriesScreen> createState() => _RiderDeliveriesScreenState();
}

class _RiderDeliveriesScreenState extends State<RiderDeliveriesScreen> {
  List<Map<String, dynamic>> _activeDeliveries = [];
  List<Map<String, dynamic>> _availableDeliveries = [];

  bool _isLoadingActive = true;
  bool _isLoadingAvailable = true;
  String _errorMessageActive = '';
  String _errorMessageAvailable = '';

  String _serverBaseUrl = '';
  String _baseApiUrlGetAvailable = '';
  String _baseApiUrlGetActive = '';
  String _baseApiUrlAccept = '';

  @override
  void initState() {
    super.initState();
    _loadConfigAndFetchAllDeliveries();
  }

  Future<void> _loadConfigAndFetchAllDeliveries() async {
    await _loadApiConfig();
    if (mounted) {
      if (_baseApiUrlGetAvailable.isNotEmpty &&
          _baseApiUrlGetActive.isNotEmpty) {
        await Future.wait([
          _fetchActiveDeliveries(),
          _fetchAvailableDeliveries(),
        ]);
      } else {
        setState(() {
          _isLoadingActive = false;
          _isLoadingAvailable = false;
          _errorMessageActive = 'API configuration error.';
          _errorMessageAvailable = 'API configuration error.';
        });
      }
    }
  }

  Future<void> _loadApiConfig() async {
    try {
      await dotenv.load(fileName: ".env");
      String? env = dotenv.env['ENVIRONMENT'];
      String? serverIp = env == 'dev' ? dotenv.env['DB_HOST_EMU'] : dotenv.env['DB_HOST_IP'];
      if (serverIp != null && serverIp.isNotEmpty) {
        if (mounted) {
          _serverBaseUrl = 'http://$serverIp/waste_less_chef/';
          String riderApiBasePath = '${_serverBaseUrl}rider/';
          _baseApiUrlGetAvailable = '${riderApiBasePath}get_rider_deliveries.php';
          _baseApiUrlGetActive = '${riderApiBasePath}get_rider_active_deliveries.php';
          _baseApiUrlAccept = '${riderApiBasePath}accept_delivery.php';
        }
      }
    } catch (e) {
      if(mounted) setState(() { _errorMessageAvailable = 'Error loading app configuration.'; _errorMessageActive = 'Error loading app configuration.'; _isLoadingAvailable = false; _isLoadingActive = false; });
    }
  }

  String? getFullImageUrl(String? relativePath) {
    if (_serverBaseUrl.isNotEmpty && relativePath != null && relativePath.isNotEmpty) {
      return '$_serverBaseUrl${relativePath.startsWith('/') ? relativePath.substring(1) : relativePath}';
    }
    return null;
  }

  Future<void> _fetchAllData() async {
    if (mounted) {
      setState(() {
        _isLoadingActive = true;
        _isLoadingAvailable = true;
        _errorMessageActive = '';
        _errorMessageAvailable = '';
      });
    }
    await _loadConfigAndFetchAllDeliveries();
  }


  Future<void> _fetchActiveDeliveries() async {
    final int? riderId = await RiderSessionManager.getRiderId();
    if (riderId == null || _baseApiUrlGetActive.isEmpty || !mounted) return;

    setState(() => _isLoadingActive = true);
    try {
      final response = await http.get(Uri.parse('$_baseApiUrlGetActive?rider_id=$riderId'));
      if (mounted) {
        if(response.statusCode == 200) {
          final data = json.decode(response.body);
          if (data['success'] == true) {
            setState(() {
              _activeDeliveries = List<Map<String, dynamic>>.from(data['active_deliveries']);
              _errorMessageActive = '';
            });
          } else {
            setState(() => _errorMessageActive = data['message'] ?? 'Could not load active deliveries.');
          }
        }
      }
    } catch (e) {
      if(mounted) setState(() => _errorMessageActive = 'An error occurred: ${e.toString()}');
    } finally {
      if(mounted) setState(() => _isLoadingActive = false);
    }
  }

  Future<void> _fetchAvailableDeliveries() async {
    final String? riderLocation = await RiderSessionManager.getRiderLocation();
    final int? riderId = await RiderSessionManager.getRiderId();
    if (riderLocation == null || riderId == null || _baseApiUrlGetAvailable.isEmpty || !mounted) return;

    setState(() => _isLoadingAvailable = true);
    try {
      final uri = Uri.parse('$_baseApiUrlGetAvailable?rider_location=${Uri.encodeComponent(riderLocation)}&rider_id=$riderId');
      final response = await http.get(uri);
      if (mounted) {
        if(response.statusCode == 200) {
          final data = json.decode(response.body);
          if (data['success'] == true) {
            setState(() {
              _availableDeliveries = List<Map<String, dynamic>>.from(data['deliveries']);
              _errorMessageAvailable = '';
            });
          } else {
            setState(() => _errorMessageAvailable = data['message'] ?? 'Could not load available deliveries.');
          }
        }
      }
    } catch (e) {
      if(mounted) setState(() => _errorMessageAvailable = 'An error occurred: ${e.toString()}');
    } finally {
      if(mounted) setState(() => _isLoadingAvailable = false);
    }
  }

  Future<void> _acceptDelivery(Map<String, dynamic> delivery) async {
    final int? riderId = await RiderSessionManager.getRiderId();
    if (riderId == null || _baseApiUrlAccept.isEmpty || !mounted) return;

    setState(() => _isLoadingAvailable = true);
    try {
      final response = await http.post(
        Uri.parse(_baseApiUrlAccept),
        body: {'donation_id': delivery['DonationID'].toString(), 'rider_id': riderId.toString()},
      );
      if (mounted && response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['success'] == true) {
          final int matchId = int.tryParse(data['match_id'].toString()) ?? 0;
          final Map<String, dynamic> augmentedDetails = {...delivery, 'MatchID': matchId, 'MatchStatus': 'Accepted'};

          Navigator.push(context, MaterialPageRoute(
            builder: (context) => RiderDeliveryInProgressScreen(
              deliveryDetails: augmentedDetails, matchId: matchId,
              serverBaseUrl: _serverBaseUrl, appBaseImageUrl: _serverBaseUrl,
            ),
          ),
          ).then((_) => _fetchAllData());
        } else {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed to accept: ${data['message']}')));
        }
      }
    } catch (e) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('An error occurred: $e')));
    } finally {
      if(mounted) setState(() => _isLoadingAvailable = false);
    }
  }

  void _navigateToInProgressScreen(Map<String, dynamic> deliveryData) {
    if (_serverBaseUrl.isEmpty || !mounted) return;
    Navigator.push(context, MaterialPageRoute(
      builder: (context) => RiderDeliveryInProgressScreen(
        deliveryDetails: deliveryData, matchId: deliveryData['MatchID'] as int,
        serverBaseUrl: _serverBaseUrl, appBaseImageUrl: _serverBaseUrl,
      ),
    ),
    ).then((_) => _fetchAllData());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: RefreshIndicator(
        onRefresh: _fetchAllData,
        color: Theme.of(context).primaryColor,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildSectionHeader(context, "My Active Deliveries", Icons.local_shipping, Theme.of(context).primaryColorDark),
                _buildActiveDeliveriesSection(),

                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0),
                  child: Divider(thickness: 1, color: Colors.grey[300]),
                ),
                const SizedBox(height: 16),

                _buildSectionHeader(context, "Available New Deliveries", Icons.new_releases, Colors.green.shade700),
                _buildAvailableDeliveriesSection(),

                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActiveDeliveriesSection() {
    if (_isLoadingActive) return _buildLoadingIndicator();
    if (_errorMessageActive.isNotEmpty) return _buildErrorWidget(_errorMessageActive, _fetchActiveDeliveries);
    if (_activeDeliveries.isEmpty) return _buildEmptyListWidget("You have no active deliveries at the moment.", Icons.history_toggle_off_outlined);

    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _activeDeliveries.length,
      itemBuilder: (context, index) {
        return _buildDeliveryCard(context, _activeDeliveries[index], true, () => _navigateToInProgressScreen(_activeDeliveries[index]));
      },
    );
  }

  Widget _buildAvailableDeliveriesSection() {
    if (_isLoadingAvailable) return _buildLoadingIndicator();
    if (_errorMessageAvailable.isNotEmpty) return _buildErrorWidget(_errorMessageAvailable, _fetchAvailableDeliveries);
    if (_availableDeliveries.isEmpty) return _buildEmptyListWidget("No new deliveries available in your area currently.", Icons.search_off_outlined);

    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _availableDeliveries.length,
      itemBuilder: (context, index) {
        return _buildDeliveryCard(context, _availableDeliveries[index], false, () => _showAcceptConfirmationDialog(_availableDeliveries[index]));
      },
    );
  }

  Widget _buildLoadingIndicator() {
    return Center(child: Padding(padding: const EdgeInsets.all(32.0), child: CircularProgressIndicator(valueColor: AlwaysStoppedAnimation<Color>(Theme.of(context).primaryColor))));
  }

  Widget _buildSectionHeader(BuildContext context, String title, IconData icon, Color color) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 12.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, color: color, size: 28),
          const SizedBox(width: 10),
          Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600, color: color)),
        ],
      ),
    );
  }

  Widget _buildErrorWidget(String message, VoidCallback onRetry) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline, color: Colors.red.shade400, size: 48),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center, style: TextStyle(color: Colors.red.shade700, fontSize: 16)),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              icon: const Icon(Icons.refresh, color: Colors.white), label: const Text('Try Again', style: TextStyle(color: Colors.white)),
              onPressed: onRetry, style: ElevatedButton.styleFrom(backgroundColor: Theme.of(context).primaryColor),
            )
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyListWidget(String message, IconData icon) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 40.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 60, color: Colors.grey[400]),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center, style: TextStyle(fontSize: 17, color: Colors.grey[600])),
          ],
        ),
      ),
    );
  }

  // *** WIDGET UPDATED TO SHOW DETAILED ITEMS ***
  Widget _buildDeliveryCard(BuildContext context, Map<String, dynamic> delivery, bool isActive, VoidCallback onTapAction) {
    final donatorImage = getFullImageUrl(delivery['DonatorProfileImage']?.toString());
    DateTime? donationDateTime = delivery['DonationDate'] != null ? DateTime.tryParse(delivery['DonationDate']) : null;
    final List<dynamic> items = delivery['items'] ?? [];

    Color statusChipBgColor = Colors.grey.shade200;
    Color statusChipTextColor = Colors.grey.shade800;
    String statusText = delivery['MatchStatus'] ?? "Unknown";
    if (isActive) {
      switch (statusText.toLowerCase()) {
        case 'accepted':
          statusChipBgColor = Colors.blue.shade50; statusChipTextColor = Colors.blue.shade700; break;
        case 'pickedup':
          statusChipBgColor = Colors.orange.shade50; statusChipTextColor = Colors.orange.shade700; break;
        default:
          statusChipBgColor = Colors.teal.shade50; statusChipTextColor = Colors.teal.shade700;
      }
    }

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      elevation: 4, shadowColor: Colors.grey.withOpacity(0.3),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        onTap: onTapAction,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(radius: 28, backgroundColor: Colors.grey[200], backgroundImage: donatorImage != null ? NetworkImage(donatorImage) : null,
                    child: donatorImage == null ? Icon(Icons.person, size: 28, color: Colors.grey[500]) : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('From: ${delivery['DonatorUsername'] ?? 'N/A'}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: Colors.black87)),
                        if(delivery['DonatorPhone'] != null) Text('Phone: ${delivery['DonatorPhone']}', style: TextStyle(fontSize: 13.5, color: Colors.grey[700])),
                        if (isActive) Padding(
                          padding: const EdgeInsets.only(top: 6.0),
                          child: Chip(
                            label: Text(statusText, style: TextStyle(fontSize: 11.5, color: statusChipTextColor, fontWeight: FontWeight.w500)),
                            backgroundColor: statusChipBgColor, padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Divider(height: 24, thickness: 0.8, color: Colors.grey[200]),

              _buildInfoRow(Icons.storefront_outlined, 'Pickup:', delivery['Pickup_Location'] ?? 'N/A', Theme.of(context).primaryColor),
              _buildInfoRow(Icons.food_bank_outlined, 'Deliver To:', delivery['FoodBankName'] ?? delivery['Drop_Off_Location'] ?? 'User Drop-off', Colors.green.shade600),

              if (donationDateTime != null)
                _buildInfoRow(Icons.event_available_outlined, 'Scheduled:', DateFormat('EEE, MMM dd, hh:mm a').format(donationDateTime), Colors.deepPurpleAccent.shade100),

              const SizedBox(height: 8),

              // *** NEW ITEMS SECTION ***
              if (items.isNotEmpty) ...[
                Text("Items to Collect:", style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.grey[850])),
                const SizedBox(height: 5),
                ...items.map((item) => Padding(
                  padding: const EdgeInsets.only(left: 8.0, bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text("• ", style: TextStyle(color: Colors.black54, fontWeight: FontWeight.bold)),
                      Expanded(child: Text(item['ItemName'] ?? 'Unknown', style: TextStyle(color: Colors.grey[800]))),
                      Text("Qty: ${item['Quantity']}${item['Weight_Gram'] != null ? ' (${item['Weight_Gram']}g each)' : ''}", style: TextStyle(color: Colors.grey[600], fontSize: 13)),
                    ],
                  ),
                )).toList(),
                const SizedBox(height: 10),
              ],

              if (delivery['DonationDescription'] != null && delivery['DonationDescription'].toString().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4.0),
                  child: _buildInfoRow(Icons.notes_outlined, 'Notes:', delivery['DonationDescription'], Colors.grey.shade600),
                ),

              const SizedBox(height: 16),

              if (!isActive)
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.check_circle_outline, color: Colors.white, size: 20),
                    label: const Text('Accept Delivery', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
                    onPressed: onTapAction,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green.shade600, padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                )
              else
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    icon: Icon(Icons.arrow_forward, size: 18, color: Theme.of(context).primaryColor),
                    label: Text("View Details", style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Theme.of(context).primaryColor)),
                    onPressed: onTapAction,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value, Color iconColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: iconColor),
          const SizedBox(width: 12),
          Text('$label ', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: Colors.grey[850])),
          Expanded(child: Text(value, style: TextStyle(fontSize: 14.5, color: Colors.grey[700], height: 1.3))),
        ],
      ),
    );
  }

  void _showAcceptConfirmationDialog(Map<String, dynamic> delivery) {
    showDialog(
      context: context,
      builder: (BuildContext ctx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Icon(Icons.touch_app_outlined, color: Theme.of(context).primaryColor),
              const SizedBox(width: 8),
              const Expanded(child: Text('Confirm Acceptance', maxLines: 1, overflow: TextOverflow.ellipsis)),
            ],
          ),
          titleTextStyle: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
          content: Text(
            'Are you sure you want to accept this delivery from ${delivery['DonatorUsername'] ?? 'N/A'} to ${delivery['FoodBankName'] ?? 'User Drop-off'}?',
            style: TextStyle(fontSize: 16, color: Colors.grey[700], height: 1.4),
          ),
          actionsPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          actions: <Widget>[
            TextButton(
              child: Text('Cancel', style: TextStyle(fontSize: 15, color: Colors.grey[600])),
              onPressed: () => Navigator.of(ctx).pop(),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green.shade600, foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              ),
              child: const Text('Accept', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              onPressed: () {
                Navigator.of(ctx).pop();
                _acceptDelivery(delivery);
              },
            ),
          ],
        );
      },
    );
  }
}