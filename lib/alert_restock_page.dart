import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:waste_less_chef/session_manager.dart';

// Model class for a restock item
class RestockItem {
  final int foodId;
  final String foodName;
  final String? foodImage;
  final String category;
  final DateTime earliestExpiry;
  final int totalQuantity;

  RestockItem({
    required this.foodId,
    required this.foodName,
    this.foodImage,
    required this.category,
    required this.earliestExpiry,
    required this.totalQuantity,
  });

  factory RestockItem.fromJson(Map<String, dynamic> json) {
    return RestockItem(
      foodId: json['FoodID'],
      foodName: json['FoodName'] ?? 'Unknown Item',
      foodImage: json['FoodImage'],
      category: json['Category'] ?? 'General',
      earliestExpiry: DateTime.tryParse(json['EarliestExpiry'] ?? '') ?? DateTime.now(),
      totalQuantity: json['TotalQuantity'] ?? 0,
    );
  }
}

class AlertRestockPage extends StatefulWidget {
  const AlertRestockPage({super.key});

  @override
  State<AlertRestockPage> createState() => _AlertRestockPageState();
}

class _AlertRestockPageState extends State<AlertRestockPage> {
  bool _isLoading = true;
  String? _errorMessage;
  List<RestockItem> _restockItems = [];
  String _baseAppUrl = "";
  int? _currentUserId;

  final Color _themeColor = const Color(0xFF5A8F7B);
  final Color _scaffoldBgColor = const Color(0xFFF0F4F3);

  @override
  void initState() {
    super.initState();
    _loadConfigAndFetchData();
  }

  Future<void> _loadConfigAndFetchData() async {
    await _loadEnv();
    if (mounted) {
      if (_currentUserId == null || _baseAppUrl.isEmpty) {
        setState(() {
          _isLoading = false;
          _errorMessage = _currentUserId == null
              ? "User not identified. Please log in again."
              : "App configuration error. Cannot fetch alerts.";
        });
        return;
      }
      await _fetchRestockAlerts();
    }
  }

  Future<void> _loadEnv() async {
    String? userIdStr = SessionManager.getUserId();
    if (userIdStr != null && userIdStr.isNotEmpty) {
      _currentUserId = int.tryParse(userIdStr);
    }

    if (!dotenv.isInitialized) {
      try {
        await dotenv.load(fileName: ".env");
      } catch (e) {
        print("AlertRestockPage: Error loading .env file: $e");
      }
    }
    if (dotenv.isInitialized) {
      final env = dotenv.env['ENVIRONMENT'];
      final serverIp = env == 'dev' ? dotenv.env['DB_HOST_EMU'] : dotenv.env['DB_HOST_IP'];
      if (serverIp != null && serverIp.isNotEmpty) {
        String tempUrl = 'http://$serverIp/waste_less_chef';
        _baseAppUrl = tempUrl.endsWith('/') ? tempUrl.substring(0, tempUrl.length - 1) : tempUrl;
      }
    }
  }

  Future<void> _fetchRestockAlerts({bool showLoading = true}) async {
    if (_currentUserId == null || _baseAppUrl.isEmpty) return;

    if (showLoading) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final response = await http.post(
        Uri.parse('$_baseAppUrl/get_restock_alerts.php'),
        body: {'user_id': _currentUserId.toString()},
      ).timeout(const Duration(seconds: 20));

      if (!mounted) return;

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['success'] == true && data['items'] != null) {
          List<dynamic> itemsJson = data['items'];
          setState(() {
            _restockItems = itemsJson.map((json) => RestockItem.fromJson(json)).toList();
            _isLoading = false;
          });
        } else {
          setState(() {
            _isLoading = false;
            _errorMessage = data['message'] ?? 'Failed to load restock alerts.';
          });
        }
      } else {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Server error (${response.statusCode}).';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Connection error. Please check your network.';
      });
      print("Error fetching restock alerts: $e");
    }
  }

  String _getFullImageUrl(String? relativePath) {
    if (relativePath == null || relativePath.isEmpty || _baseAppUrl.isEmpty) {
      return "";
    }
    String pathSegment = relativePath.startsWith('/') ? relativePath.substring(1) : relativePath;
    return "$_baseAppUrl/$pathSegment";
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _scaffoldBgColor,
      appBar: AppBar(
        title: const Text('Restock Alerts', style: TextStyle(fontWeight: FontWeight.w600, color: Colors.white)),
        backgroundColor: _themeColor,
        elevation: 1.0,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: RefreshIndicator(
        onRefresh: () => _fetchRestockAlerts(showLoading: false),
        color: _themeColor,
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return Center(child: CircularProgressIndicator(valueColor: AlwaysStoppedAnimation<Color>(_themeColor)));
    }
    if (_errorMessage != null) {
      return _buildErrorState();
    }
    if (_restockItems.isEmpty) {
      return _buildEmptyState();
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 16.0),
      itemCount: _restockItems.length,
      itemBuilder: (context, index) {
        return _buildRestockItemCard(_restockItems[index]);
      },
    );
  }

  Widget _buildRestockItemCard(RestockItem item) {
    String fullImageUrl = _getFullImageUrl(item.foodImage);
    String formattedDate = DateFormat('MMMM d, yyyy').format(item.earliestExpiry);
    int daysUntilExpiry = item.earliestExpiry.difference(DateTime.now()).inDays;

    return Card(
      elevation: 2,
      margin: const EdgeInsets.only(bottom: 12.0),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.0)),
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8.0),
              child: fullImageUrl.isNotEmpty
                  ? Image.network(
                fullImageUrl,
                width: 70, height: 70, fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) =>
                    Container(width: 70, height: 70, color: Colors.grey.shade200, child: Icon(Icons.restaurant_menu, color: Colors.grey.shade400)),
              )
                  : Container(width: 70, height: 70, color: Colors.grey.shade200, child: Icon(Icons.restaurant_menu, color: Colors.grey.shade400)),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.foodName,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    "You have ${item.totalQuantity} unit(s) in total.",
                    style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    daysUntilExpiry >= 0
                        ? "First batch expires on $formattedDate"
                        : "First batch expired on $formattedDate",
                    style: TextStyle(
                      fontSize: 13,
                      color: daysUntilExpiry < 3 ? Colors.red.shade600 : Colors.orange.shade800,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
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
            Icon(Icons.cloud_off, color: Colors.red.shade300, size: 80),
            const SizedBox(height: 20),
            const Text('An Error Occurred', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            Text(_errorMessage!, textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade600)),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              icon: const Icon(Icons.refresh, color: Colors.white),
              label: const Text('RETRY', style: TextStyle(color: Colors.white)),
              onPressed: () => _fetchRestockAlerts(),
              style: ElevatedButton.styleFrom(backgroundColor: _themeColor),
            ),
          ],
        ),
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
            Icon(Icons.check_circle_outline_rounded, color: _themeColor, size: 90),
            const SizedBox(height: 20),
            Text(
              'All Good!',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: _themeColor),
            ),
            const SizedBox(height: 10),
            Text(
              'You have no items expiring in the next 7 days. Your inventory is in great shape!',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: Colors.grey.shade600, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}