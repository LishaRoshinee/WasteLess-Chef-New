// lib/foodbank/fb_food_requests_screen.dart
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'fb_request_details_screen.dart';

// --- Data Models (can be moved to a separate file e.g., models.dart) ---
class FoodRequestItem {
  final int requestItemId;
  final String itemName;
  final double requestedQuantity;
  double approvedQuantity;
  String itemStatus;
  final String? unit;
  final DateTime? expiryDate;

  FoodRequestItem({
    required this.requestItemId,
    required this.itemName,
    required this.requestedQuantity,
    required this.approvedQuantity,
    required this.itemStatus,
    this.unit,
    this.expiryDate,
  });

  factory FoodRequestItem.fromJson(Map<String, dynamic> json) {
    return FoodRequestItem(
      requestItemId: (json['RequestItemID'] is String
          ? int.tryParse(json['RequestItemID'] ?? '0')
          : json['RequestItemID'] as int?) ?? 0,
      itemName: json['item_name'] ?? 'Unknown Item',
      requestedQuantity: double.tryParse(json['RequestedQuantity']?.toString() ?? '0') ?? 0.0,
      approvedQuantity: double.tryParse(json['ApprovedQuantity']?.toString() ?? '0') ?? 0.0,
      itemStatus: json['ItemStatus'] ?? 'Pending',
      unit: json['unit'],
      expiryDate: json['ExpiryDate'] != null ? DateTime.tryParse(json['ExpiryDate']) : null,
    );
  }

  Map<String, dynamic> toJsonForUpdate() {
    return {
      'request_item_id': requestItemId,
      'approved_quantity': approvedQuantity,
      'item_status': itemStatus,
    };
  }
}

class FoodRequest {
  final int requestId;
  final String requesterName;
  final String requesterPhone;
  final String requesterAddress;
  final String requesterEmail;
  final String? reasonForRequest;
  final DateTime preferredPickupDateTime;
  String status;
  final DateTime requestDate;
  String? adminNotes;
  final List<FoodRequestItem> items;

  FoodRequest({
    required this.requestId,
    required this.requesterName,
    required this.requesterPhone,
    required this.requesterAddress,
    required this.requesterEmail,
    this.reasonForRequest,
    required this.preferredPickupDateTime,
    required this.status,
    required this.requestDate,
    this.adminNotes,
    required this.items,
  });

  factory FoodRequest.fromJson(Map<String, dynamic> json) {
    var itemsList = json['items'] as List? ?? [];
    List<FoodRequestItem> parsedItems = itemsList.map((i) => FoodRequestItem.fromJson(i)).toList();

    return FoodRequest(
      requestId: (json['RequestID'] is String
          ? int.tryParse(json['RequestID'] ?? '0')
          : json['RequestID'] as int?) ?? 0,
      requesterName: json['RequesterName'] ?? 'N/A',
      requesterPhone: json['RequesterPhone'] ?? 'N/A',
      requesterAddress: json['RequesterAddress'] ?? 'N/A',
      requesterEmail: json['RequesterEmail'] ?? 'N/A',
      reasonForRequest: json['ReasonForRequest'],
      preferredPickupDateTime: DateTime.tryParse(json['PreferredPickupDateTime'] ?? '') ?? DateTime.now(),
      status: json['Status'] ?? 'Unknown',
      requestDate: DateTime.tryParse(json['RequestDate'] ?? '') ?? DateTime.now(),
      adminNotes: json['AdminNotes'],
      items: parsedItems,
    );
  }
}
// --- End of Data Models ---


class FbFoodRequestsScreen extends StatefulWidget {
  final int? foodbankId;
  final String baseAppUrl;

  const FbFoodRequestsScreen({
    super.key,
    required this.foodbankId,
    required this.baseAppUrl,
  });

  @override
  State<FbFoodRequestsScreen> createState() => _FbFoodRequestsScreenState();
}

class _FbFoodRequestsScreenState extends State<FbFoodRequestsScreen> {
  List<FoodRequest> _foodRequests = [];
  bool _isLoading = true;
  String? _errorMessage;

  static const Color primaryColor = Color(0xFF5A8F7B);
  static const Color scaffoldBackgroundColor = Colors.white; // Added for clarity

  @override
  void initState() {
    super.initState();
    if (widget.foodbankId != null && widget.baseAppUrl.isNotEmpty) {
      _fetchFoodRequests();
    } else {
      setState(() {
        _isLoading = false;
        _errorMessage = "Food bank data or server configuration is missing.";
      });
    }
  }

  Future<void> _fetchFoodRequests() async {
    if (widget.foodbankId == null) {
      setState(() { _isLoading = false; _errorMessage = "Food Bank ID is not available."; });
      return;
    }
    setState(() { _isLoading = true; _errorMessage = null; });

    try {
      final response = await http.post(
        Uri.parse('${widget.baseAppUrl}foodbank/get_food_requests.php'),
        body: {'FoodBankID': widget.foodbankId.toString()},
      ).timeout(const Duration(seconds: 20));

      if (!mounted) return;

      if (response.statusCode == 200) {
        final responseBody = response.body;
        if (responseBody.trim().startsWith('<')) {
          print("HTML error received from get_food_requests.php: $responseBody");
          setState(() { _errorMessage = "Server error. Please check server logs."; _isLoading = false; });
          return;
        }
        final data = json.decode(responseBody);
        if (data['status'] == 'success') {
          List<dynamic> requestsData = data['requests'] ?? [];
          setState(() {
            _foodRequests = requestsData.map((jsonMap) => FoodRequest.fromJson(jsonMap)).toList();
            _isLoading = false;
          });
        } else {
          setState(() { _errorMessage = data['message'] ?? 'Failed to load food requests.'; _isLoading = false; });
        }
      } else {
        setState(() { _errorMessage = 'Server error: ${response.statusCode}. Please try again.'; _isLoading = false; });
      }
    } catch (e) {
      if (!mounted) return;
      print("Error fetching food requests: $e");
      setState(() { _errorMessage = 'An error occurred: ${e.toString()}.'; _isLoading = false; });
    }
  }

  void _navigateToDetails(FoodRequest request) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => FbRequestDetailsScreen(
          foodRequest: request,
          foodbankId: widget.foodbankId!,
          baseAppUrl: widget.baseAppUrl,
        ),
      ),
    );

    if (result == true && mounted) {
      _fetchFoodRequests();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.foodbankId == null || widget.baseAppUrl.isEmpty) {
      return Scaffold( // Added Scaffold for consistent background
        backgroundColor: scaffoldBackgroundColor,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Text(
              _errorMessage ?? "Food bank information is not properly configured for this screen.",
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.red.shade700, fontSize: 16),
            ),
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: scaffoldBackgroundColor, // Set background to white
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: primaryColor))
          : _errorMessage != null
          ? Center(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.error_outline, color: Colors.red.shade300, size: 48),
              SizedBox(height: 16),
              Text(
                _errorMessage!,
                style: TextStyle(color: Colors.red.shade700, fontSize: 16),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 16),
              ElevatedButton.icon(
                icon: Icon(Icons.refresh),
                label: Text("Try Again"),
                onPressed: _fetchFoodRequests,
                style: ElevatedButton.styleFrom(backgroundColor: primaryColor),
              )
            ],
          ),
        ),
      )
          : _foodRequests.isEmpty
          ? Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.inbox_outlined, size: 60, color: Colors.grey.shade400),
              SizedBox(height: 16),
              Text('No food requests found.', style: TextStyle(fontSize: 18, color: Colors.grey.shade700)),
              SizedBox(height: 8),
              Text('Pull down to refresh.', style: TextStyle(fontSize: 14, color: Colors.grey.shade500)),
            ],
          )
      )
          : RefreshIndicator(
        onRefresh: _fetchFoodRequests,
        color: primaryColor,
        child: ListView.separated( // Using separated for a cleaner look
          padding: const EdgeInsets.all(12.0),
          itemCount: _foodRequests.length,
          separatorBuilder: (context, index) => SizedBox(height: 10), // Spacing between cards
          itemBuilder: (context, index) {
            final request = _foodRequests[index];
            return Card(
              elevation: 2.0, // Slightly reduced elevation
              margin: EdgeInsets.zero, // Margin handled by ListView padding and separator
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.0)), // More rounded corners
              child: InkWell(
                onTap: () => _navigateToDetails(request),
                borderRadius: BorderRadius.circular(12.0),
                child: Padding(
                  padding: const EdgeInsets.all(16.0), // Increased padding inside card
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            request.requesterName,
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: primaryColor),
                          ),
                          Icon(Icons.chevron_right, size: 24, color: Colors.grey.shade600)
                        ],
                      ),
                      SizedBox(height: 4),
                      Text('Request ID: ${request.requestId}', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                      SizedBox(height: 12),
                      _buildDetailRow(Icons.phone_outlined, request.requesterPhone, context),
                      _buildDetailRow(Icons.calendar_today_outlined,
                          'Pickup: ${request.preferredPickupDateTime.toLocal().toString().substring(0, 16)}', context),
                      _buildDetailRow(Icons.label_important_outline,
                          'Status: ${request.status}', context,
                          statusColor: _getStatusColor(request.status),
                          valueStyle: TextStyle(fontWeight: FontWeight.w600)),
                      SizedBox(height: 8),
                      Text('Items Requested: ${request.items.length}',
                          style: TextStyle(fontSize: 14, color: Colors.black54, fontWeight: FontWeight.w500)),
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

  Widget _buildDetailRow(IconData icon, String text, BuildContext context, {Color? statusColor, TextStyle? valueStyle}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0), // Adjusted padding
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center, // Center align items vertically
        children: [
          Icon(icon, size: 20, color: primaryColor.withOpacity(0.8)), // Themed icon color
          SizedBox(width: 10),
          Expanded(
              child: Text(
                text,
                style: valueStyle ?? Theme.of(context).textTheme.bodyMedium?.copyWith(color: statusColor ?? Colors.black87),
              )
          ),
        ],
      ),
    );
  }

  Color _getStatusColor(String status) {
    status = status.toLowerCase();
    if (status == 'pending') return Colors.orange.shade800;
    if (status == 'approvedbyfoodbank' || status == 'readyforpickup') return Colors.green.shade700;
    if (status == 'collected') return Colors.blue.shade700;
    if (status == 'rejectedbyfoodbank' || status == 'cancelledbyfoodbank' || status == 'cancelledbyuser') return Colors.red.shade700;
    return Colors.black87;
  }
}