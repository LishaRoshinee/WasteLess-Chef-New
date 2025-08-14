// home.dart
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:waste_less_chef/session_manager.dart';
import 'bottom_bar.dart';
import 'sidebar.dart';
// import 'package:waste_less_chef/chat/chat_models.dart'; // Not directly used here anymore but keep if other parts need it
import 'package:waste_less_chef/notifications_screen.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'track_delivery_screen.dart';
import 'package:fl_chart/fl_chart.dart'; // Added for Pie Chart

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String? username;
  int? currentUserId;
  String baseAppUrl = '';
  int _totalUnreadNotifications = 0;

  Map<String, dynamic>? _activeDeliveryDetails;
  Timer? _activeDeliveryPollingTimer;
  bool _isFetchingActiveDelivery = false;

  Timer? _notificationPollingTimer;

  List<dynamic> _expiringItems = [];
  bool _isLoadingExpiringItems = true;
  Map<String, dynamic>? _dashboardStats;
  bool _isLoadingDashboardStats = true;

  final List<Color> _pieChartColors = [
    Colors.blue.shade400,
    Colors.red.shade400,
    Colors.green.shade400,
    Colors.yellow.shade600,
    Colors.purple.shade400,
    Colors.orange.shade400,
    Colors.teal.shade400,
    Colors.pink.shade300,
    Colors.indigo.shade300,
    Colors.lime.shade500,
  ];


  @override
  void initState() {
    super.initState();
    _loadUserDataAndConfig().then((_) {
      if (currentUserId != null && baseAppUrl.isNotEmpty) {
        _fetchTotalUnreadNotificationCount();
        _startNotificationPolling();
        _fetchActiveDeliveryForUser();
        _startActiveDeliveryPolling();
        _fetchExpiringItems();
        _fetchDashboardStats();
      } else {
        if (mounted) {
          setState(() {
            _isLoadingExpiringItems = false;
            _isLoadingDashboardStats = false;
          });
        }
        print("HomeScreen: UserID or baseAppUrl not available. Cannot fetch data.");
      }
    });
  }

  @override
  void dispose() {
    _notificationPollingTimer?.cancel();
    _activeDeliveryPollingTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadUserDataAndConfig() async {
    username = SessionManager.getUsername();
    String? userIdStr = SessionManager.getUserId();

    if (userIdStr != null && userIdStr.isNotEmpty) {
      currentUserId = int.tryParse(userIdStr);
      if (currentUserId == null) {
        print("HomeScreen: Failed to parse UserID from string: $userIdStr");
      }
    } else {
      print("HomeScreen: UserID is null or empty from SessionManager.");
    }

    if (!dotenv.isInitialized) {
      try {
        await dotenv.load(fileName: ".env");
      } catch (e) {
        print("HomeScreen: Error loading .env file: $e");
      }
    }

    if (dotenv.isInitialized) {
      final env = dotenv.env['ENVIRONMENT'];
      final serverIp = env == 'dev' ? dotenv.env['DB_HOST_EMU'] : dotenv.env['DB_HOST_IP'];
      if (serverIp != null && serverIp.isNotEmpty) {
        String tempUrl = 'http://$serverIp/waste_less_chef';
        if(tempUrl.endsWith('/')){
          baseAppUrl = tempUrl.substring(0, tempUrl.length -1);
        } else {
          baseAppUrl = tempUrl;
        }
      } else {
        print("HomeScreen: Server IP not found in .env. Functionality might be affected.");
        baseAppUrl = ''; // Ensure it's empty if not set
      }
    } else {
      print("HomeScreen: Dotenv not initialized. Functionality might be affected.");
      baseAppUrl = ''; // Ensure it's empty if not initialized
    }

    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _refreshData() async {
    if (currentUserId != null && baseAppUrl.isNotEmpty) {
      // Set loading states to true before fetching
      if (mounted) {
        setState(() {
          _isLoadingExpiringItems = true;
          _isLoadingDashboardStats = true;
        });
      }
      await _fetchTotalUnreadNotificationCount();
      await _fetchActiveDeliveryForUser();
      await _fetchExpiringItems();
      await _fetchDashboardStats();
    } else {
      print("HomeScreen: Cannot refresh data. UserID or baseAppUrl not available.");
      if(mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not refresh data. Please check your connection or log in again.')),
        );
        setState(() { // Ensure loading states are reset if refresh fails early
          _isLoadingExpiringItems = false;
          _isLoadingDashboardStats = false;
        });
      }
    }
  }

  void _startNotificationPolling() {
    _notificationPollingTimer?.cancel();
    _notificationPollingTimer = Timer.periodic(const Duration(seconds: 60), (timer) {
      if (mounted && currentUserId != null && baseAppUrl.isNotEmpty && ModalRoute.of(context)?.isCurrent == true) {
        _fetchTotalUnreadNotificationCount();
      }
    });
  }

  Future<void> _fetchTotalUnreadNotificationCount() async {
    if (currentUserId == null || baseAppUrl.isEmpty) return;
    String apiUrl = '$baseAppUrl/user/get_unread_notifications_count.php';
    try {
      final response = await http.post(Uri.parse(apiUrl), body: {
        'user_id': currentUserId.toString(),
      }).timeout(const Duration(seconds:10));
      if (mounted && response.statusCode == 200) {
        if (response.body.trim().startsWith('<')) {
          print("HTML error from get_unread_notifications_count: ${response.body}"); return;
        }
        final data = json.decode(response.body);
        if (data['success'] == true && data['total_unread_notifications'] != null) {
          if (_totalUnreadNotifications != data['total_unread_notifications']) {
            setState(() => _totalUnreadNotifications = data['total_unread_notifications']);
          }
        }
      }
    } catch (e) { print("Error fetching total unread notifications: $e");}
  }

  void _navigateToNotificationsScreen() {
    if (currentUserId == null || baseAppUrl.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cannot open notifications. User not logged in or app config error.')),
      );
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => NotificationsScreen(
          userId: currentUserId!,
          baseAppUrl: baseAppUrl,
        ),
      ),
    ).then((_) {
      if (mounted) _fetchTotalUnreadNotificationCount();
    });
  }

  void _startActiveDeliveryPolling() {
    _activeDeliveryPollingTimer?.cancel();
    _activeDeliveryPollingTimer = Timer.periodic(const Duration(seconds: 20), (timer) {
      if (mounted && currentUserId != null && baseAppUrl.isNotEmpty && ModalRoute.of(context)?.isCurrent == true) {
        _fetchActiveDeliveryForUser();
      }
    });
  }

  Future<void> _fetchActiveDeliveryForUser() async {
    if (currentUserId == null || baseAppUrl.isEmpty || _isFetchingActiveDelivery) return;
    if (mounted) setState(() => _isFetchingActiveDelivery = true);
    String apiUrl = '$baseAppUrl/user/get_active_delivery_for_user.php';
    try {
      final response = await http.post(Uri.parse(apiUrl), body: {
        'user_id': currentUserId.toString(),
      }).timeout(const Duration(seconds: 15));
      if (mounted) {
        if (response.statusCode == 200) {
          if (response.body.trim().startsWith('<')) {
            print("HTML error from get_active_delivery_for_user: ${response.body}");
            if (_activeDeliveryDetails != null) setState(() => _activeDeliveryDetails = null);
            return;
          }
          final data = json.decode(response.body);
          if (data['success'] == true && data['active_delivery'] != null) {
            if (!mapsAreEqual(_activeDeliveryDetails, data['active_delivery'])) {
              setState(() => _activeDeliveryDetails = data['active_delivery']);
            }
          } else {
            if (_activeDeliveryDetails != null) {
              setState(() => _activeDeliveryDetails = null);
            }
          }
        } else {
          print("Error fetching active delivery: ${response.statusCode}");
          if (_activeDeliveryDetails != null) {
            setState(() => _activeDeliveryDetails = null);
          }
        }
      }
    } catch (e) {
      print("Exception fetching active delivery: $e");
      if (mounted && _activeDeliveryDetails != null) {
        setState(() => _activeDeliveryDetails = null);
      }
    } finally {
      if (mounted) setState(() => _isFetchingActiveDelivery = false);
    }
  }

  bool mapsAreEqual(Map<String, dynamic>? map1, Map<String, dynamic>? map2) {
    if (map1 == null && map2 == null) return true;
    if (map1 == null || map2 == null) return false;
    if (map1.length != map2.length) return false;
    for (final key in map1.keys) {
      if (!map2.containsKey(key) || map1[key] != map2[key]) {
        return false;
      }
    }
    return true;
  }

  void _navigateToTrackDeliveryScreen() {
    if (_activeDeliveryDetails == null || currentUserId == null || baseAppUrl.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open delivery tracking details.')),
      );
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => TrackDeliveryScreen(
          deliveryDetails: _activeDeliveryDetails!,
          baseAppUrl: baseAppUrl,
        ),
      ),
    ).then((_) {
      if(mounted) _fetchActiveDeliveryForUser();
    });
  }

  Future<void> _fetchExpiringItems() async {
    if (currentUserId == null || baseAppUrl.isEmpty) {
      if (mounted) setState(() => _isLoadingExpiringItems = false);
      return;
    }
    if(mounted) setState(() => _isLoadingExpiringItems = true);
    String apiUrl = '$baseAppUrl/home/get_expiring_items.php';
    try {
      final response = await http.post(Uri.parse(apiUrl), body: {
        'user_id': currentUserId.toString(),
      }).timeout(const Duration(seconds:15));

      if (mounted) {
        if (response.statusCode == 200) {
          if (response.body.trim().startsWith('<')) {
            print("HTML error from get_expiring_items: ${response.body}");
            setState(() { _expiringItems = []; });
            return;
          }
          final data = json.decode(response.body);
          if (data['success'] == true && data['items'] != null) {
            setState(() {
              _expiringItems = List<dynamic>.from(data['items']);
            });
          } else {
            setState(() { _expiringItems = []; });
            print("Failed to fetch expiring items: ${data['message']}");
          }
        } else {
          setState(() { _expiringItems = []; });
          print("Error fetching expiring items: ${response.statusCode}");
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() { _expiringItems = []; });
      }
      print("Exception fetching expiring items: $e");
    } finally {
      if (mounted) setState(() => _isLoadingExpiringItems = false);
    }
  }

  Future<void> _fetchDashboardStats() async {
    if (currentUserId == null || baseAppUrl.isEmpty) {
      if (mounted) setState(() => _isLoadingDashboardStats = false);
      return;
    }
    if(mounted) setState(() => _isLoadingDashboardStats = true);
    String apiUrl = '$baseAppUrl/home/get_dashboard_stats.php';
    try {
      final response = await http.post(Uri.parse(apiUrl), body: {
        'user_id': currentUserId.toString(),
      }).timeout(const Duration(seconds:15));

      if (mounted) {
        if (response.statusCode == 200) {
          if (response.body.trim().startsWith('<')) {
            print("HTML error from get_dashboard_stats: ${response.body}");
            setState(() { _dashboardStats = null; });
            return;
          }
          final data = json.decode(response.body);
          if (data['success'] == true) {
            setState(() {
              _dashboardStats = data;
            });
          } else {
            setState(() { _dashboardStats = null; });
            print("Failed to fetch dashboard stats: ${data['message']}");
          }
        } else {
          setState(() { _dashboardStats = null; });
          print("Error fetching dashboard stats: ${response.statusCode}");
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() { _dashboardStats = null; });
      }
      print("Exception fetching dashboard stats: $e");
    } finally {
      if(mounted) setState(() => _isLoadingDashboardStats = false);
    }
  }


  Widget _buildProgressSection() {
    if (_isLoadingDashboardStats && _dashboardStats == null) {
      return Card(
        elevation: 2,
        margin: const EdgeInsets.symmetric(vertical: 8),
        child: SizedBox(
          height: 280, // Approximate height for loading state
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    if (_dashboardStats == null) {
      return Card(
        elevation: 2,
        margin: const EdgeInsets.symmetric(vertical: 8),
        child: Container(
          height: 280,
          padding: const EdgeInsets.all(16.0),
          child: Center(child: Text("Could not load progress data. Pull to refresh.", textAlign: TextAlign.center)),
        ),
      );
    }

    double totalPotentialWasteKg = _dashboardStats?['total_potential_waste_current_month_kg']?.toDouble() ?? 0.0;
    List<dynamic> pieDataRaw = _dashboardStats?['waste_breakdown_by_category'] ?? [];
    List<PieChartSectionData> pieSections = [];
    double totalPieValue = 0;

    for (var item in pieDataRaw) {
      totalPieValue += (item['value'] as num).toDouble();
    }

    if (totalPieValue > 0) {
      for (int i = 0; i < pieDataRaw.length; i++) {
        final item = pieDataRaw[i];
        final value = (item['value'] as num).toDouble();
        // Ensure percentage calculation is robust, handle totalPieValue being zero if all values are zero
        final percentage = totalPieValue > 0 ? (value / totalPieValue) * 100 : 0.0;
        pieSections.add(
          PieChartSectionData(
            color: _pieChartColors[i % _pieChartColors.length],
            value: value,
            title: '${percentage.toStringAsFixed(0)}%',
            radius: 60, // Increased radius
            titleStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white, shadows: [Shadow(color: Colors.black, blurRadius: 2)]),
          ),
        );
      }
    }


    return Card(
      elevation: 2,
      margin: const EdgeInsets.symmetric(vertical: 8.0),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("Monthly Food Waste Outlook", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Text(
                "Potential food waste this month: ${totalPotentialWasteKg.toStringAsFixed(2)} kg",
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.normal, color: Colors.black54)
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 200, // Adjusted height
              child: pieSections.isNotEmpty
                  ? Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: PieChart(
                      PieChartData(
                        sections: pieSections,
                        centerSpaceRadius: 30, // Adjusted center space
                        sectionsSpace: 2,
                        pieTouchData: PieTouchData(
                          touchCallback: (FlTouchEvent event, pieTouchResponse) {
                            // Optional: Handle touch events
                          },
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 20),
                  Expanded(
                    flex: 1,
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: pieDataRaw.length,
                      itemBuilder: (context, index) {
                        final item = pieDataRaw[index];
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2.0),
                          child: Row(
                            children: [
                              Container(
                                width: 12,
                                height: 12,
                                color: _pieChartColors[index % _pieChartColors.length],
                              ),
                              const SizedBox(width: 6),
                              Expanded(child: Text(item['category'], style: TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis)),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              )
                  : const Center(child: Text("No potential waste data for this month yet, or all items are being utilized.", textAlign: TextAlign.center, style: TextStyle(color: Colors.grey))),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTotalUsageSection() {
    if (_isLoadingDashboardStats && _dashboardStats == null) {
      return Card(
        elevation: 2,
        margin: const EdgeInsets.symmetric(vertical: 8),
        child: SizedBox(
          height: 180, // Approximate height
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    if (_dashboardStats == null || _dashboardStats?['total_usage_stats'] == null) {
      return Card(
        elevation: 2,
        margin: const EdgeInsets.symmetric(vertical: 8),
        child: Container(
          height: 180,
          padding: const EdgeInsets.all(16.0),
          child: Center(child: Text("Could not load impact data. Pull to refresh.", textAlign: TextAlign.center)),
        ),
      );
    }

    final usageStats = _dashboardStats!['total_usage_stats'];
    double wasteReducedPercentage = (usageStats['waste_reduced_percentage'] as num?)?.toDouble() ?? 0.0;
    String wasteReducedMessage = usageStats['waste_reduced_message'] as String? ?? "Track your progress!";

    double savingsAchieved = (usageStats['savings_achieved_this_month'] as num?)?.toDouble() ?? 0.0;
    double savingsTarget = (usageStats['savings_target_this_month'] as num?)?.toDouble() ?? 1.0; // Avoid division by zero
    String savingsMessage = usageStats['savings_message'] as String? ?? "Start saving!";
    double savingsProgress = savingsTarget > 0 ? (savingsAchieved / savingsTarget).clamp(0.0, 1.0) : 0.0;


    return Card(
      elevation: 2,
      margin: const EdgeInsets.symmetric(vertical: 8.0),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("Your Impact This Month", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            Row(children: [ const Icon(Icons.eco, color: Colors.green, size: 20), SizedBox(width: 10), Text("Food Saved from Waste", style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15))]),
            SizedBox(height: 5),
            Text(wasteReducedMessage, style: TextStyle(fontSize: 13, color: Colors.black87)),
            SizedBox(height: 8),
            LinearProgressIndicator(value: wasteReducedPercentage, color: Colors.green, backgroundColor: Colors.green.shade100, minHeight: 8, borderRadius: BorderRadius.circular(4)),
            SizedBox(height: 20),
            Row(children: [Icon(Icons.savings_outlined, color: Colors.blueAccent, size: 20), SizedBox(width: 10), Text("Value of Donated Food", style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15))]),
            SizedBox(height: 5),
            Text(savingsMessage, style: TextStyle(fontSize: 13, color: Colors.black87)),
            SizedBox(height: 8),
            LinearProgressIndicator(value: savingsProgress, color: Colors.blueAccent, backgroundColor: Colors.blueAccent.shade100, minHeight: 8, borderRadius: BorderRadius.circular(4)),
          ],
        ),
      ),
    );
  }

  Widget _buildExpiringSoonSection() {
    if (_isLoadingExpiringItems) {
      return const Center(child: Padding(
        padding: EdgeInsets.all(16.0),
        child: CircularProgressIndicator(),
      ));
    }
    if (_expiringItems.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        margin: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [BoxShadow(color: Colors.grey.withOpacity(0.1), spreadRadius: 1, blurRadius: 3)],
        ),
        child: const Center(child: Text("🎉 No items expiring soon!", style: TextStyle(fontSize: 16, color: Colors.grey))),
      );
    }

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(), // Important: HomeScreen's SingleChildScrollView handles scrolling
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 0.85, // Adjust aspect ratio for item height
      ),
      itemCount: _expiringItems.length,
      itemBuilder: (context, index) {
        final item = _expiringItems[index];

        // --- FIX: Robust Image URL Construction ---
        String? relativeImagePath = item['FoodImageRelativePath'];
        String? imageUrl;

        if (baseAppUrl.isNotEmpty && relativeImagePath != null && relativeImagePath.isNotEmpty) {
          String sanitizedBase = baseAppUrl.endsWith('/') ? baseAppUrl.substring(0, baseAppUrl.length - 1) : baseAppUrl;
          String sanitizedPath = relativeImagePath.startsWith('/') ? relativeImagePath.substring(1) : relativeImagePath;
          imageUrl = '$sanitizedBase/$sanitizedPath';
        }

        return ExpiryItem(
          name: item['FoodName'] ?? 'Unknown Item',
          daysLeft: (item['DaysLeft'] as num?)?.toInt() ?? 0,
          imageUrl: imageUrl,
        );
      },
    );
  }


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      drawer: Sidebar(),
      bottomNavigationBar: BottomBar(),
      appBar: AppBar(
        backgroundColor: const Color(0xFF5A8F7B),
        title: Text('Welcome, ${username ?? "User"}!', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white)),
        actions: [
          IconButton(
            icon: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                const Icon(Icons.notifications),
                if (_totalUnreadNotifications > 0)
                  Positioned(right: -4, top: -4, child: Container(
                    padding: const EdgeInsets.all(2), decoration: BoxDecoration(color: Colors.orangeAccent, borderRadius: BorderRadius.circular(8)),
                    constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                    child: Text(_totalUnreadNotifications > 9 ? '9+' : '$_totalUnreadNotifications', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
                  )),
              ],
            ),
            color: Colors.white,
            tooltip: 'Notifications',
            onPressed: _navigateToNotificationsScreen,
          ),
        ],
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Stack(
        children: [
          RefreshIndicator(
            onRefresh: _refreshData,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                  12.0, // Reduced horizontal padding
                  12.0,
                  12.0,
                  _activeDeliveryDetails != null ? 90.0 : 20.0
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildProgressSection(),
                  const SizedBox(height: 16), // Reduced spacing
                  _buildTotalUsageSection(),
                  const SizedBox(height: 16), // Reduced spacing
                  Padding(
                    padding: const EdgeInsets.only(left: 4.0, bottom: 8.0), // Slight indent for section title
                    child: const Text("Expiring Soon", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  ),
                  _buildExpiringSoonSection(),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
          if (_activeDeliveryDetails != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _buildActiveDeliveryBanner(_activeDeliveryDetails!),
            ),
        ],
      ),
    );
  }

  Widget _buildActiveDeliveryBanner(Map<String, dynamic> delivery) {
    String riderName = delivery['RiderName'] ?? 'Your Rider';
    String status = delivery['MatchStatus'] ?? 'In Progress';
    String foodBankName = delivery['FoodBankName'] ?? delivery['Drop_Off_Location'] ?? 'Destination';
    String riderImageRelativePath = delivery['RiderProfilePicture'] ?? '';
    String? fullRiderImageUrl;

    if (baseAppUrl.isNotEmpty && riderImageRelativePath.isNotEmpty) {
      String path = riderImageRelativePath.startsWith('/') ? riderImageRelativePath.substring(1) : riderImageRelativePath;
      fullRiderImageUrl = "$baseAppUrl/$path";
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _navigateToTrackDeliveryScreen,
        child: Container(
          height: 70,
          margin: const EdgeInsets.only(left: 8.0, right: 8.0, bottom: 8.0, top: 4.0),
          padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
          decoration: BoxDecoration(
            color: Colors.green.shade700,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.2),
                blurRadius: 6,
                offset: const Offset(0, 3),
              )
            ],
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: Colors.white.withOpacity(0.8),
                backgroundImage: fullRiderImageUrl != null ? NetworkImage(fullRiderImageUrl) : null,
                onBackgroundImageError: fullRiderImageUrl != null ? (e,s) => print("Banner rider img err $e for $fullRiderImageUrl") : null,
                child: fullRiderImageUrl == null ? Icon(Icons.delivery_dining, size: 25, color: Colors.green.shade800) : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '$riderName is on the way to $foodBankName',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Status: $status. Tap to track.',
                      style: TextStyle(color: Colors.white.withOpacity(0.9), fontSize: 12),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.arrow_forward_ios, color: Colors.white.withOpacity(0.8), size: 18),
            ],
          ),
        ),
      ),
    );
  }
}


class ExpiryItem extends StatelessWidget {
  final String name;
  final int daysLeft;
  final String? imageUrl;

  const ExpiryItem({
    super.key,
    required this.name,
    required this.daysLeft,
    this.imageUrl,
  });

  @override
  Widget build(BuildContext context) {
    Color dayColor = Colors.green.shade600;
    String daysText = "$daysLeft ${daysLeft == 1 ? 'day' : 'days'} left";
    if (daysLeft <= 0) {
      dayColor = Colors.red.shade700;
      daysText = "Expired";
    } else if (daysLeft <= 2) {
      dayColor = Colors.red.shade600;
    } else if (daysLeft <= 4) {
      dayColor = Colors.orange.shade700;
    }

    return Card(
      elevation: 1.5,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      clipBehavior: Clip.antiAlias, // Ensures child respects border radius
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, // Make column items stretch
        children: [
          Expanded( // Image takes available vertical space
            flex: 3, // Give more space to image
            child: Container(
              color: Colors.grey[200], // Background for image area
              child: imageUrl != null && imageUrl!.isNotEmpty
                  ? Image.network(
                imageUrl!,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) =>
                const Icon(Icons.restaurant_menu, size: 40, color: Colors.grey),
                loadingBuilder: (BuildContext context, Widget child, ImageChunkEvent? loadingProgress) {
                  if (loadingProgress == null) return child;
                  return Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2.0,
                      value: loadingProgress.expectedTotalBytes != null
                          ? loadingProgress.cumulativeBytesLoaded / loadingProgress.expectedTotalBytes!
                          : null,
                    ),
                  );
                },
              )
                  : const Icon(Icons.restaurant_menu, size: 40, color: Colors.grey),
            ),
          ),
          Expanded( // Text content area
            flex: 2, // Less space for text compared to image
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8.0), // Remove vertical padding
              // --- FIX: Wrap the Column with a SingleChildScrollView ---
              child: SingleChildScrollView(
                physics: const NeverScrollableScrollPhysics(), // Prevent user scrolling
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center, // Center text vertically
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const SizedBox(height: 4), // Add some space from the top
                    Text(
                      name,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      daysText,
                      style: TextStyle(color: dayColor, fontWeight: FontWeight.w600, fontSize: 12),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 4), // Add some space at the bottom
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}