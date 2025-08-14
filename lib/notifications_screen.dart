// lib/notifications_screen.dart
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:waste_less_chef/rating_screen.dart';

class NotificationListItem {
  final int notificationId;
  final int? matchId;
  final String type;
  final String title;
  final String? message;
  final DateTime createdAt;
  bool isRead;
  final int? riderId;
  final String? riderName;

  NotificationListItem({
    required this.notificationId,
    this.matchId,
    required this.type,
    required this.title,
    this.message,
    required this.createdAt,
    required this.isRead,
    this.riderId,
    this.riderName,
  });

  factory NotificationListItem.fromJson(Map<String, dynamic> json) {
    return NotificationListItem(
      notificationId: int.tryParse(json['NotificationID'].toString()) ?? 0,
      matchId: json['MatchID'] != null ? int.tryParse(json['MatchID'].toString()) : null,
      type: json['NotificationType'] ?? 'Other',
      title: json['Title'] ?? 'Notification',
      message: json['Message'],
      createdAt: json['CreatedAt'] != null ? DateTime.parse(json['CreatedAt']) : DateTime.now(),
      isRead: json['IsRead'] == true || json['IsRead'] == 1 || json['IsRead'] == '1',
      riderId: json['RiderID'] != null ? int.tryParse(json['RiderID'].toString()) : null,
      riderName: json['RiderName'],
    );
  }
}

class NotificationsScreen extends StatefulWidget {
  final int userId;
  final String baseAppUrl;

  const NotificationsScreen({
    super.key,
    required this.userId,
    required this.baseAppUrl,
  });

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  List<NotificationListItem> _notifications = [];
  bool _isLoading = true;
  String _errorMessage = '';

  @override
  void initState() {
    super.initState();
    _fetchNotifications();
  }

  Future<void> _fetchNotifications() async {
    if (!mounted) return;
    setState(() { _isLoading = true; _errorMessage = ''; });
    String apiUrl = '${widget.baseAppUrl}/user/get_user_notifications.php';
    print("Fetching notifications from: $apiUrl");
    try {
      final response = await http.post(Uri.parse(apiUrl), body: {'user_id': widget.userId.toString()}).timeout(const Duration(seconds: 15));
      if (mounted) {
        if (response.statusCode == 200) {
          final responseBody = response.body;
          if (responseBody.trim().startsWith('<')) {
            print("HTML error on get_user_notifications: $responseBody");
            setState(() { _errorMessage = "Server error (HTML response)."; _isLoading = false; });
            return;
          }
          final data = json.decode(responseBody);
          if (data['success'] == true && data['notifications'] != null) {
            _notifications = (data['notifications'] as List).map((item) => NotificationListItem.fromJson(item)).toList();
          } else {
            _errorMessage = data['message'] ?? 'Failed to load notifications.';
            if ((data['notifications'] as List?)?.isEmpty ?? true) {
              _notifications = [];
            }
          }
        } else {
          _errorMessage = 'Error fetching notifications: ${response.statusCode}';
          print("Error fetching notifications: ${response.statusCode} - ${response.body}");
        }
      }
    } catch (e) {
      if (mounted) _errorMessage = 'An error occurred: ${e.toString()}';
      print("Exception fetching notifications: $e");
    }
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _markNotificationAsRead(int notificationId, int index) async {
    if (mounted && !_notifications[index].isRead) {
      setState(() => _notifications[index].isRead = true);
    }
    String apiUrl = '${widget.baseAppUrl}/user/mark_notification_read.php';
    print("Marking notification read: $apiUrl");
    try {
      final response = await http.post(Uri.parse(apiUrl), body: {
        'notification_id': notificationId.toString(),
        'user_id': widget.userId.toString()
      });

      if (mounted) {
        if (response.statusCode == 200) {
          if (response.body.trim().startsWith('<')) {
            print("HTML error from mark_notification_read: ${response.body}");
            return;
          }
          try {
            final data = json.decode(response.body);
            if (data['success'] == true) {
              print("Notification $notificationId marked as read on server.");
            } else {
              print("Failed to mark notification $notificationId as read on server: ${data['message']}");
            }
          } catch (e) {
            print("Exception decoding JSON from mark_notification_read: $e. Response body: ${response.body}");
          }
        } else {
          print("Error marking notification $notificationId as read server-side: ${response.statusCode}");
        }
      }
    } catch (e) {
      if (mounted) {
        print("Exception marking as read: $e");
      }
    }
  }

  void _handleNotificationTap(NotificationListItem notification, int index) {
    if (!notification.isRead) {
      _markNotificationAsRead(notification.notificationId, index);
    }

    if (notification.type == 'RateDelivery' && notification.matchId != null && notification.riderId != null) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => RatingScreen(
            matchId: notification.matchId!,
            riderId: notification.riderId!,
            riderName: notification.riderName ?? 'Rider',
            userId: widget.userId,
            baseAppUrl: widget.baseAppUrl,
          ),
        ),
      ).then((ratingSubmitted) {
        if (ratingSubmitted == true && mounted) {
          _fetchNotifications();
        }
      });
    } else {
      showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(notification.title),
            content: Text(notification.message ?? "No further details available."),
            actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text("OK"))],
          ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("My Notifications"),
        backgroundColor: Theme.of(context).primaryColor,
        foregroundColor: Colors.white,
      ),
      body: RefreshIndicator(
        onRefresh: _fetchNotifications,
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _errorMessage.isNotEmpty
            ? Center(
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(_errorMessage,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.red)),
                  const SizedBox(height: 10),
                  ElevatedButton(
                      onPressed: _fetchNotifications,
                      child: const Text("Retry"))
                ]),
          ),
        )
            : _notifications.isEmpty
            ? const Center(
            child: Padding(
              padding: EdgeInsets.all(16.0),
              child: Text("You have no notifications yet.", style: TextStyle(fontSize: 16, color: Colors.grey)),
            )
        )
            : ListView.separated(
          itemCount: _notifications.length,
          separatorBuilder: (context, index) => const Divider(height: 0),
          itemBuilder: (context, index) {
            final notification = _notifications[index];
            return ListTile(
              leading: Icon(
                notification.type == 'RateDelivery'
                    ? Icons.star_half_outlined
                    : notification.type == 'NewChatMessage'
                    ? Icons.chat_bubble_outline
                    : notification.type == 'PointsAwarded'
                    ? Icons.emoji_events_outlined
                // ======================= NEW CODE =======================
                    : notification.type == 'ItemExpired'
                    ? Icons.warning_amber_rounded // Icon for expired items
                // ===================== END NEW CODE =====================
                    : Icons.notifications_active_outlined, // Default
                color: notification.isRead
                    ? Colors.grey
                    : Theme.of(context).colorScheme.secondary,
              ),
              title: Text(notification.title,
                  style: TextStyle(
                      fontWeight: notification.isRead
                          ? FontWeight.normal
                          : FontWeight.bold)),
              subtitle: notification.message != null &&
                  notification.message!.isNotEmpty
                  ? Text(notification.message!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis)
                  : null,
              trailing: Text(
                  DateFormat('MMM d, hh:mm a')
                      .format(notification.createdAt.toLocal()),
                  style: const TextStyle(
                      fontSize: 10, color: Colors.grey)),
              onTap: () => _handleNotificationTap(notification, index),
            );
          },
        ),
      ),
    );
  }
}