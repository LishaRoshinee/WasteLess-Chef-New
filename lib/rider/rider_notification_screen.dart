// lib/rider/rider_notification_screen.dart
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:waste_less_chef/rider/rider_session_manager.dart';

class RiderNotificationScreen extends StatefulWidget {
  final Function(int)? onNavigateToTab; // Optional: callback to change tab on RiderHomeScreen

  const RiderNotificationScreen({super.key, this.onNavigateToTab});

  @override
  State<RiderNotificationScreen> createState() => _RiderNotificationScreenState();
}

class _RiderNotificationScreenState extends State<RiderNotificationScreen> {
  List<Map<String, dynamic>> _notifications = [];
  bool _isLoading = true;
  String _errorMessage = '';
  String _baseAppUrl = '';
  int? _riderId;

  static const Color primaryColor = Color(0xFF5A8F7B);
  static const Color textColorPrimary = Colors.black87;
  static const Color textColorSecondary = Colors.black54;

  @override
  void initState() {
    super.initState();
    _initializeAndLoadNotifications();
  }

  Future<void> _initializeAndLoadNotifications() async {
    await _loadConfig();
    _riderId = await RiderSessionManager.getRiderId();
    if (_riderId == null || _baseAppUrl.isEmpty) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = _riderId == null ? "Rider not logged in." : "App configuration error.";
        });
      }
      return;
    }
    await _fetchNotifications();
  }

  Future<void> _loadConfig() async {
    if (!dotenv.isInitialized) {
      try { await dotenv.load(fileName: ".env"); } catch (e) { print("RiderNotificationScreen: .env load error $e");}
    }
    if (dotenv.isInitialized) {
      final env = dotenv.env['ENVIRONMENT'];
      final serverIp = env == 'dev' ? dotenv.env['DB_HOST_EMU'] : dotenv.env['DB_HOST_IP'];
      if (serverIp != null && serverIp.isNotEmpty) {
        if (mounted) {
          setState(() {
            _baseAppUrl = 'http://$serverIp/waste_less_chef/';
          });
        }
      } else {
        print("RiderNotificationScreen: Server IP for API is not configured.");
      }
    }
  }

  Future<void> _fetchNotifications() async {
    if (_riderId == null || _baseAppUrl.isEmpty || !mounted) return;

    if (mounted) setState(() { _isLoading = true; _errorMessage = ''; });

    String apiUrl = '${_baseAppUrl}rider/get_rider_notifications.php?rider_id=$_riderId';
    try {
      final response = await http.get(Uri.parse(apiUrl)).timeout(const Duration(seconds: 20));
      if (mounted) {
        if (response.statusCode == 200) {
          final responseBody = response.body;
          if (responseBody.trim().startsWith('<')) {
            setState(() { _isLoading = false; _errorMessage = 'Server error (HTML response).'; });
            return;
          }
          final data = json.decode(responseBody);
          if (data['success'] == true && data['notifications'] != null) {
            setState(() {
              _notifications = List<Map<String, dynamic>>.from(data['notifications']);
              _isLoading = false;
            });
          } else {
            setState(() { _isLoading = false; _errorMessage = data['message'] ?? 'Failed to load notifications.'; });
          }
        } else {
          setState(() { _isLoading = false; _errorMessage = 'Server error: ${response.statusCode}.'; });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() { _isLoading = false; _errorMessage = 'Error fetching notifications: $e'; });
      }
    }
  }

  IconData _getNotificationIcon(String? type) {
    switch (type) {
      case 'new_request':
        return Icons.local_shipping_outlined;
      case 'delivery_completed':
        return Icons.check_circle_outline;
      case 'chat_message':
        return Icons.chat_bubble_outline;
      case 'system_update':
      case 'system': // from mock
        return Icons.info_outline;
      case 'rating_received':
        return Icons.star_outline;
      default:
        return Icons.notifications_none_outlined;
    }
  }

  Future<void> _markAsRead(int notificationId) async {
    if (_riderId == null || _baseAppUrl.isEmpty || !mounted) return;

    String apiUrl = '${_baseAppUrl}rider/mark_notification_read.php';
    try {
      final response = await http.post(
        Uri.parse(apiUrl),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'rider_id': _riderId,
          'notification_id': notificationId,
        }),
      );

      if (mounted && response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['success'] == true) {
          setState(() {
            final index = _notifications.indexWhere((n) => n['id'] == notificationId);
            if (index != -1) {
              _notifications[index]['isRead'] = true;
            }
          });
        } else {
          print('Failed to mark notification as read: ${data['message']}');
          // Optionally show a small error to user
        }
      } else if (mounted) {
        print('Error marking notification read: ${response.statusCode}');
      }
    } catch (e) {
      if (mounted) print('Exception marking notification read: $e');
    }
  }

  void _handleNotificationTap(Map<String, dynamic> notification) {
    final int notificationId = notification['id'] as int;
    final bool isRead = notification['isRead'] as bool;
    final String? type = notification['type'] as String?;
    // final int? relatedId = notification['related_id'] as int?; // Use if needed for navigation

    if (!isRead) {
      _markAsRead(notificationId);
    }

    if (type == 'new_request') {
      // Navigate to Deliveries tab (index 1)
      if (widget.onNavigateToTab != null) {
        widget.onNavigateToTab!(1);
        Navigator.of(context).pop(); // Close notification screen
      } else {
        // Fallback if callback not provided, just pop or navigate to a default
        // This might happen if RiderNotificationScreen is pushed from somewhere else
        print("Navigate to Deliveries tab (index 1)");
        // If RiderHomeScreen is the root of this navigator stack, this will work.
        // Otherwise, more complex navigation (e.g. GlobalKey) is needed.
        Navigator.of(context).popUntil((route) => route.isFirst);
        // Then, you'd need a way to tell RiderHomeScreen to switch to tab 1.
        // This is where a state management solution (Provider, Riverpod, Bloc)
        // or a GlobalKey for RiderHomeScreen's state would be very helpful.
        // For now, just popping.
        if (Navigator.canPop(context)) Navigator.of(context).pop();

      }
    } else if (type == 'delivery_completed') {
      // Maybe navigate to earnings or a specific delivery history item if you have one
      print('Delivery completed notification tapped. Related ID: ${notification['related_id']}');
      // For now, just stay on screen or pop
    } else {
      print('Notification tapped: ${notification['title']}');
    }
  }


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,

      appBar: AppBar(
        title: const Text('Notifications', style: TextStyle(color: Colors.white)),
        backgroundColor: primaryColor,
        iconTheme: const IconThemeData(color: Colors.white),
        elevation: 1,
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: primaryColor))
          : _errorMessage.isNotEmpty
          ? Center(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(_errorMessage, style: TextStyle(color: Colors.red.shade700, fontSize: 16), textAlign: TextAlign.center,),
              const SizedBox(height: 10),
              ElevatedButton.icon(
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
                onPressed: _initializeAndLoadNotifications,
                style: ElevatedButton.styleFrom(backgroundColor: primaryColor, foregroundColor: Colors.white),
              )
            ],
          ),
        ),
      )
          : _notifications.isEmpty
          ? Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.notifications_off_outlined, size: 60, color: Colors.grey[400]),
            const SizedBox(height: 16),
            Text(
              'You have no notifications yet.',
              style: TextStyle(fontSize: 17, color: Colors.grey[600]),
            ),
            const SizedBox(height: 10),
            ElevatedButton.icon(
              icon: const Icon(Icons.refresh),
              label: const Text('Refresh'),
              onPressed: _fetchNotifications,
              style: ElevatedButton.styleFrom(backgroundColor: primaryColor, foregroundColor: Colors.white),
            )
          ],
        ),
      )
          : RefreshIndicator(
        onRefresh: _fetchNotifications,
        color: primaryColor,
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(vertical: 0), // No vertical padding for list itself
          itemCount: _notifications.length,
          separatorBuilder: (context, index) => Divider(height: 0.5, indent: 70, endIndent: 16, color: Colors.grey[300]),
          itemBuilder: (context, index) {
            final notification = _notifications[index];
            final bool isRead = notification['isRead'] as bool? ?? false; // Safely handle null
            final String timestampString = notification['timestamp'] as String? ?? DateTime.now().toIso8601String();

            return Material(
              color: isRead ? Colors.white : primaryColor.withOpacity(0.05),
              child: InkWell(
                onTap: () => _handleNotificationTap(notification),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 14.0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          CircleAvatar(
                            backgroundColor: primaryColor.withOpacity(isRead ? 0.15 : 0.25),
                            child: Icon(
                              _getNotificationIcon(notification['type'] as String?),
                              color: isRead ? primaryColor.withOpacity(0.7) : primaryColor,
                              size: 24,
                            ),
                            radius: 22,
                          ),
                          if(!isRead)
                            Positioned(
                              top: 0,
                              right: 0,
                              child: Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                    color: Colors.orangeAccent,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: Colors.white, width: 1.5)
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              notification['title'] as String? ?? 'Notification',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: isRead ? FontWeight.w500 : FontWeight.bold,
                                color: textColorPrimary,
                              ),
                            ),
                            if (notification['message'] != null && (notification['message'] as String).isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4.0),
                                child: Text(
                                  notification['message'] as String,
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: textColorSecondary,
                                    fontWeight: isRead ? FontWeight.normal : FontWeight.w500,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            Padding(
                              padding: const EdgeInsets.only(top: 6.0),
                              child: Text(
                                _formatTimestamp(timestampString),
                                style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Removed the separate unread dot here, integrated into CircleAvatar Stack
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

  String _formatTimestamp(String isoTimestamp) {
    // No change needed here if it's working
    try {
      final dateTime = DateTime.parse(isoTimestamp).toLocal();
      final now = DateTime.now();
      final difference = now.difference(dateTime);

      if (difference.inDays > 1) {
        return '${difference.inDays}d ago';
      } else if (difference.inDays == 1) {
        return 'Yesterday at ${TimeOfDay.fromDateTime(dateTime).format(context)}';
      } else if (now.day != dateTime.day) { // Handles cases like "yesterday" if just crossed midnight
        return 'Yesterday at ${TimeOfDay.fromDateTime(dateTime).format(context)}';
      }
      else if (difference.inHours >= 1) {
        return '${difference.inHours}h ago';
      } else if (difference.inMinutes >= 1) {
        return '${difference.inMinutes}m ago';
      } else {
        return 'Just now';
      }
    } catch (e) {
      return '';
    }
  }
}