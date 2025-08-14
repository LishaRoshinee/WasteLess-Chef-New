import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:waste_less_chef/rider/rider_history.dart';
import 'package:waste_less_chef/rider/rider_session_manager.dart';
import 'package:waste_less_chef/login.dart';
import 'package:waste_less_chef/rider/rider_deliveries.dart';
import 'package:waste_less_chef/rider/rider_profile.dart';
import 'package:waste_less_chef/rider/rider_earnings_screen.dart';
import 'package:waste_less_chef/rider/bottombar_rider.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:waste_less_chef/rider/rider_notification_screen.dart';

class RiderHomeScreen extends StatefulWidget {
  const RiderHomeScreen({super.key});

  @override
  State<RiderHomeScreen> createState() => _RiderHomeScreenState();
}

class _RiderHomeScreenState extends State<RiderHomeScreen> {
  int _currentIndex = 0;

  int _totalUnreadNotificationsCount = 0;
  Timer? _pollingTimer;
  String? _riderLocation;
  int? _riderId;
  String _baseAppUrl = '';
  int _dialogTriggerNewAvailableRequestCount = 0;

  static const Color primaryColor = Color(0xFF5A8F7B);
  static const Color accentColor = Color(0xFF4A7C6A);
  static const Color scaffoldBackgroundColor = Colors.white;
  static const Color textColorPrimary = Colors.black87;
  static const Color textColorSecondary = Colors.black54;

  @override
  void initState() {
    super.initState();
    _loadRiderDataAndStartPolling();
  }

  @override
  void dispose() {
    _pollingTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadRiderDataAndStartPolling() async {
    _riderId = await RiderSessionManager.getRiderId();
    _riderLocation = await RiderSessionManager.getRiderLocation();

    if (!dotenv.isInitialized) {
      try { await dotenv.load(fileName: ".env"); } catch (e) { print("RiderHomeScreen: .env load error $e");}
    }
    if (dotenv.isInitialized) {
      final env = dotenv.env['ENVIRONMENT'];
      final serverIp = env == 'dev' ? dotenv.env['DB_HOST_EMU'] : dotenv.env['DB_HOST_IP'];
      if (serverIp != null && serverIp.isNotEmpty) {
        _baseAppUrl = 'http://$serverIp/waste_less_chef/';
      } else {
        print("RiderHomeScreen: Server IP for API is not configured.");
      }
    }

    if (mounted && _riderId != null && _baseAppUrl.isNotEmpty) {
      await _fetchTotalUnreadNotificationsCount();
      if (_riderLocation != null && _riderLocation!.isNotEmpty) {
        await _fetchNewAvailableRequestsForDialog();
      }
      _startPolling();
    } else {
      print("RiderHomeScreen: Rider data or base URL missing, cannot poll.");
    }
  }

  void _startPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = Timer.periodic(const Duration(seconds: 20), (timer) {
      if (mounted && _riderId != null && _baseAppUrl.isNotEmpty && ModalRoute.of(context)!.isCurrent) {
        _fetchTotalUnreadNotificationsCount();
        if (_riderLocation != null && _riderLocation!.isNotEmpty) {
          _fetchNewAvailableRequestsForDialog();
        }
      }
    });
  }

  Future<void> _fetchTotalUnreadNotificationsCount() async {
    if (_riderId == null || _baseAppUrl.isEmpty) return;
    String apiUrl = '${_baseAppUrl}rider/get_total_unread_notifications_count.php?rider_id=$_riderId';
    try {
      final response = await http.get(Uri.parse(apiUrl)).timeout(const Duration(seconds: 15));
      if (mounted && response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['success'] == true && data['unread_count'] != null) {
          int currentTotalUnread = data['unread_count'];
          if (_totalUnreadNotificationsCount != currentTotalUnread) {
            setState(() => _totalUnreadNotificationsCount = currentTotalUnread);
          }
        }
      }
    } catch (e) { /* Silent catch */ }
  }

  Future<void> _fetchNewAvailableRequestsForDialog() async {
    if (_riderId == null || _riderLocation == null || _riderLocation!.isEmpty || _baseAppUrl.isEmpty) return;
    String apiUrl = '${_baseAppUrl}rider/get_new_delivery_requests_count.php?rider_id=$_riderId&rider_location=${Uri.encodeComponent(_riderLocation!)}';
    try {
      final response = await http.get(Uri.parse(apiUrl)).timeout(const Duration(seconds: 15));
      if (mounted && response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['success'] == true && data['new_request_count'] != null) {
          int currentAvailableCount = data['new_request_count'];
          bool showDialogNotification = (_dialogTriggerNewAvailableRequestCount == 0 && currentAvailableCount > 0);
          if (_dialogTriggerNewAvailableRequestCount != currentAvailableCount) {
            _dialogTriggerNewAvailableRequestCount = currentAvailableCount;
          }
          if (showDialogNotification && currentAvailableCount > 0 && _currentIndex == 0 && ModalRoute.of(context)!.isCurrent) {
            _showNewRequestAvailableDialog(currentAvailableCount);
          }
        }
      }
    } catch (e) { /* Silent catch */ }
  }

  void _showNewRequestAvailableDialog(int numberOfNewRequests) {
    if (!mounted || _currentIndex != 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ModalRoute.of(context)!.isCurrent) {
        showDialog(
          context: context,
          builder: (BuildContext context) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15.0)),
            title: Row(children: [Icon(Icons.new_releases_outlined, color: primaryColor, size: 28), const SizedBox(width: 12), const Expanded(child: Text('New Opportunities!', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20)))]),
            content: Text('There are $numberOfNewRequests new delivery requests available in your area. Would you like to view them now?', style: TextStyle(fontSize: 16, color: textColorSecondary, height: 1.4)),
            actions: [
              TextButton(child: const Text('LATER', style: TextStyle(color: textColorSecondary, fontWeight: FontWeight.bold)), onPressed: () => Navigator.of(context).pop()),
              ElevatedButton.icon(icon: const Icon(Icons.local_shipping_outlined, size: 18), label: const Text('VIEW DELIVERIES'), style: ElevatedButton.styleFrom(backgroundColor: primaryColor, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10), textStyle: const TextStyle(fontWeight: FontWeight.bold)),
                onPressed: () {
                  Navigator.of(context).pop();
                  setState(() => _currentIndex = 1); // Switch to Deliveries tab
                },
              ),
            ],
          ),
        );
      }
    });
  }

  Future<void> _logout() async {
    bool? confirmLogout = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15.0)),
        title: const Text('Confirm Logout', style: TextStyle(fontWeight: FontWeight.bold, color: textColorPrimary)),
        content: const Text('Are you sure you want to log out?', style: TextStyle(color: textColorSecondary)),
        actions: <Widget>[
          TextButton(child: Text('Cancel', style: TextStyle(color: textColorSecondary, fontWeight: FontWeight.w500)), onPressed: () => Navigator.of(context).pop(false)),
          ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade600, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8.0))), child: const Text('Logout', style: TextStyle(fontWeight: FontWeight.bold)), onPressed: () => Navigator.of(context).pop(true)),
        ],
      ),
    );

    if (confirmLogout == true) {
      await RiderSessionManager.clearSession();
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (context) => const LoginPage()), (Route<dynamic> route) => false);
    }
  }

  final List<Widget> _screens = [
    const RiderDashboard(),
    const RiderDeliveriesScreen(),
    const RiderHistoryScreen(),
    const RiderEarningsScreen(),
    const RiderProfileScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text('Rider Dashboard', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        backgroundColor: primaryColor,
        elevation: 1,
        iconTheme: const IconThemeData(color: Colors.white),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.notifications_outlined),
                if (_totalUnreadNotificationsCount > 0)
                  Positioned(
                    right: -5, top: -5,
                    child: Container(
                      padding: const EdgeInsets.all(2.5),
                      decoration: BoxDecoration(color: Colors.redAccent, shape: BoxShape.circle, border: Border.all(color: primaryColor, width: 1.5)),
                      constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                      child: Text(_totalUnreadNotificationsCount > 9 ? '9+' : '$_totalUnreadNotificationsCount', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
                    ),
                  ),
              ],
            ),
            iconSize: 26, tooltip: 'View Notifications',
            onPressed: () {
              Navigator.push(context, MaterialPageRoute(builder: (context) => RiderNotificationScreen(
                onNavigateToTab: (tabIndex) {
                  if (mounted) setState(() => _currentIndex = tabIndex);
                },
              ))).then((_) {
                _fetchTotalUnreadNotificationsCount();
                if (_riderLocation != null && _riderLocation!.isNotEmpty) {
                  _fetchNewAvailableRequestsForDialog();
                }
              });
            },
          ),
          IconButton(
            icon: const Icon(Icons.logout_outlined), iconSize: 26, tooltip: 'Logout',
            onPressed: _logout,
          ),
          const SizedBox(width: 8),
        ],
      ),
      // *** MODIFIED: Replaced IndexedStack to prevent premature initialization ***
      body: _screens[_currentIndex],
      bottomNavigationBar: RiderBottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (index) {
          if (mounted) setState(() => _currentIndex = index);
        },
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.dashboard_outlined), activeIcon: Icon(Icons.dashboard), label: 'Home'),
          BottomNavigationBarItem(icon: Icon(Icons.local_shipping_outlined), activeIcon: Icon(Icons.local_shipping), label: 'Deliveries'),
          BottomNavigationBarItem(icon: Icon(Icons.history_outlined), activeIcon: Icon(Icons.history), label: 'History'),
          BottomNavigationBarItem(icon: Icon(Icons.account_balance_wallet_outlined), activeIcon: Icon(Icons.account_balance_wallet), label: 'Earnings'),
          BottomNavigationBarItem(icon: Icon(Icons.person_outline), activeIcon: Icon(Icons.person), label: 'Profile'),
        ],
      ),
    );
  }
}

// RiderDashboard class remains unchanged but its earnings will now reflect the WalletBalance
class RiderDashboard extends StatefulWidget {
  const RiderDashboard({super.key});
  @override
  State<RiderDashboard> createState() => _RiderDashboardState();
}

class _RiderDashboardState extends State<RiderDashboard> {
  Map<String, dynamic> _dashboardStats = {
    'completed': '0',
    'pending': '0',
    'rating': '0',
    'average_rating_display': 'N/A',
    'earnings': '\$0.00',
  };
  List<Map<String, dynamic>> _recentActivities = [];
  bool _isLoadingStats = true;
  String _baseAppUrlDash = '';

  static const Color primaryColor = Color(0xFF5A8F7B);
  static const Color accentColor = Color(0xFF4A7C6A);
  static const Color cardHighlightColor = Color(0xFFE8F5E9);
  static const Color textColorPrimary = Colors.black87;
  static const Color textColorSecondary = Colors.black54;

  @override
  void initState() {
    super.initState();
    _loadDashboardData();
  }

  Future<void> _loadDashboardData() async {
    if (!mounted) return;
    setState(() => _isLoadingStats = true);

    if (!dotenv.isInitialized) {
      try { await dotenv.load(fileName: ".env"); } catch (e) { print("RiderDashboard: .env load error $e");}
    }
    if (dotenv.isInitialized) {
      final env = dotenv.env['ENVIRONMENT'];
      final serverIp = env == 'dev' ? dotenv.env['DB_HOST_EMU'] : dotenv.env['DB_HOST_IP'];
      if (serverIp != null && serverIp.isNotEmpty) {
        _baseAppUrlDash = 'http://$serverIp/waste_less_chef/';
      } else {
        if(mounted) setState(() { _isLoadingStats = false; });
        return;
      }
    } else {
      if(mounted) setState(() { _isLoadingStats = false; });
      return;
    }

    await _fetchDashboardStats();
    await _fetchRecentActivities();

    if (mounted) setState(() => _isLoadingStats = false);
  }

  Future<void> _fetchDashboardStats() async {
    final riderId = await RiderSessionManager.getRiderId();
    if (riderId == null || _baseAppUrlDash.isEmpty) return;

    String apiUrl = '${_baseAppUrlDash}rider/get_rider_dashboard_stats.php?rider_id=$riderId';
    try {
      final response = await http.get(Uri.parse(apiUrl)).timeout(const Duration(seconds: 15));
      if (mounted && response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['success'] == true && data['stats'] != null) {
          setState(() {
            // The 'earnings' field is now the WalletBalance from the API
            _dashboardStats = {
              'completed': data['stats']['completed_deliveries']?.toString() ?? '0',
              'pending': data['stats']['pending_deliveries']?.toString() ?? '0',
              'rating': data['stats']['total_rating_points']?.toString() ?? '0',
              'average_rating_display': data['stats']['average_rating'] != null
                  ? double.parse(data['stats']['average_rating'].toString()).toStringAsFixed(1)
                  : 'N/A',
              'earnings': '\$${data['stats']['earnings'] != null ? double.parse(data['stats']['earnings'].toString()).toStringAsFixed(2) : '0.00'}',
            };
          });
        }
      }
    } catch (e) { /* silent catch */ }
  }

  Future<void> _fetchRecentActivities() async {
    final riderId = await RiderSessionManager.getRiderId();
    if (riderId == null || _baseAppUrlDash.isEmpty) return;

    String apiUrl = '${_baseAppUrlDash}rider/get_rider_recent_activity.php?rider_id=$riderId&limit=5';
    try {
      final response = await http.get(Uri.parse(apiUrl)).timeout(const Duration(seconds: 15));
      if (mounted && response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['success'] == true && data['activities'] != null) {
          setState(() => _recentActivities = List<Map<String, dynamic>>.from(data['activities']));
        }
      }
    } catch (e) { /* silent catch */ }
  }

  String _formatTimeAgo(DateTime time) {
    final now = DateTime.now();
    final diff = now.difference(time);
    if (diff.inDays > 1) return '${diff.inDays}d ago';
    if (diff.inDays == 1) return 'Yesterday';
    if (diff.inHours >= 1) return '${diff.inHours}h ago';
    if (diff.inMinutes >= 1) return '${diff.inMinutes}m ago';
    return 'Just now';
  }

  @override
  Widget build(BuildContext context) {
    return _isLoadingStats
        ? Center(child: CircularProgressIndicator(color: primaryColor))
        : RefreshIndicator(
      onRefresh: _loadDashboardData,
      color: primaryColor,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 24.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 30,
                  backgroundColor: primaryColor.withOpacity(0.1),
                  child: Icon(Icons.motorcycle_outlined, size: 30, color: primaryColor),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FutureBuilder<String?>(
                        future: RiderSessionManager.getUsername(),
                        builder: (context, snapshot) {
                          return Text('Hello, ${snapshot.data ?? ''}!', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold, color: textColorPrimary), overflow: TextOverflow.ellipsis);
                        },
                      ),
                      const SizedBox(height: 4),
                      Text('Ready for today\'s deliveries?', style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: textColorSecondary)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 30),

            Text('Performance Overview', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold, color: textColorPrimary)),
            const SizedBox(height: 16),

            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
              childAspectRatio: 1.1,
              children: [
                _buildStatCard(context, icon: Icons.delivery_dining_outlined, value: _dashboardStats['completed']!, label: 'Completed', color: Colors.green.shade600),
                _buildStatCard(context, icon: Icons.pending_actions_outlined, value: _dashboardStats['pending']!, label: 'Pending', color: Colors.orange.shade600),
                _buildStatCard(context, icon: Icons.star_outline_rounded, value: _dashboardStats['average_rating_display']!, label: 'Avg Rating', color: Colors.amber.shade600),
                _buildStatCard(context, icon: Icons.account_balance_wallet_outlined, value: _dashboardStats['earnings']!, label: 'Balance', color: Colors.blue.shade600),
              ],
            ),
            const SizedBox(height: 30),

            Text('Recent Activity', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold, color: textColorPrimary)),
            const SizedBox(height: 16),

            if (_recentActivities.isEmpty && !_isLoadingStats)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 30.0),
                alignment: Alignment.center,
                child: Column(
                  children: [
                    Icon(Icons.history_toggle_off_outlined, size: 48, color: Colors.grey.shade400),
                    const SizedBox(height: 8),
                    Text("No recent activity to show.", style: TextStyle(color: Colors.grey.shade600, fontSize: 16)),
                  ],
                ),
              ),
            if (_recentActivities.isNotEmpty)
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _recentActivities.length,
                separatorBuilder: (context, index) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final activity = _recentActivities[index];
                  IconData iconData = Icons.info_outline;
                  Color iconColor = Colors.grey.shade600;
                  String title = activity['activity_type'] ?? 'Activity Update';
                  String subtitle = "Order D${activity['DonationID']}";
                  DateTime? activityTime = DateTime.tryParse(activity['activity_time'] ?? '');
                  String timeAgo = activityTime != null ? _formatTimeAgo(activityTime) : 'Recently';

                  switch (activity['activity_type']?.toString().toLowerCase()) {
                    case 'delivery accepted': title = "Delivery Accepted"; iconData = Icons.assignment_turned_in_outlined; iconColor = Colors.blue.shade600; break;
                    case 'delivery pickedup': title = "Item Picked Up"; iconData = Icons.local_shipping_outlined; iconColor = Colors.orange.shade600; break;
                    case 'delivery completed': title = "Delivery Completed"; iconData = Icons.task_alt_outlined; iconColor = Colors.green.shade600; break;
                    case 'delivery cancelled': title = "Delivery Cancelled"; iconData = Icons.cancel_outlined; iconColor = Colors.red.shade600; break;
                    case 'tip_received': title = "Tip Received!"; subtitle = activity['details'] ?? "From a food bank"; iconData = Icons.card_giftcard; iconColor = accentColor; break;
                  }
                  return _buildActivityItem(context, icon: iconData, color: iconColor, title: title, subtitle: subtitle, time: timeAgo);
                },
              )
          ],
        ),
      ),
    );
  }

  Widget _buildStatCard(BuildContext context, { required IconData icon, required String value, required String label, required Color color}) {
    return Card(
      elevation: 2.0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.0)), color: cardHighlightColor,
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(icon, size: 28, color: color),
            const SizedBox(height: 8),
            FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold, color: textColorPrimary), textAlign: TextAlign.center)),
            const SizedBox(height: 2),
            Text(label, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: textColorSecondary), textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  Widget _buildActivityItem(BuildContext context, { required IconData icon, required Color color, required String title, required String subtitle, required String time}) {
    return Material(
      color: Colors.white, borderRadius: BorderRadius.circular(10.0), elevation: 1.0, shadowColor: Colors.grey.withOpacity(0.2),
      child: InkWell(
        borderRadius: BorderRadius.circular(10.0), onTap: () {},
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 12.0),
          child: Row(
            children: [
              Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: color.withOpacity(0.1), shape: BoxShape.circle), child: Icon(icon, color: color, size: 20)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600, color: textColorPrimary), maxLines: 1, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 2),
                    Text(subtitle, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: textColorSecondary), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(time, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.grey.shade500)),
            ],
          ),
        ),
      ),
    );
  }
}