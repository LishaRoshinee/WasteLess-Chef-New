// lib/foodbank/fb_request_details_screen.dart
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'fb_food_requests_screen.dart';
import 'quantity_stepper.dart'; // Import the new quantity stepper

class FbRequestDetailsScreen extends StatefulWidget {
  final FoodRequest foodRequest;
  final int foodbankId;
  final String baseAppUrl;

  const FbRequestDetailsScreen({
    super.key,
    required this.foodRequest,
    required this.foodbankId,
    required this.baseAppUrl,
  });

  @override
  State<FbRequestDetailsScreen> createState() => _FbRequestDetailsScreenState();
}

class _FbRequestDetailsScreenState extends State<FbRequestDetailsScreen> {
  late FoodRequest _editableRequest;
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _adminNotesController;
  bool _isLoading = false;

  // _approvedQuantityControllers is no longer needed as QuantityStepper updates model directly
  // Map<int, TextEditingController> _approvedQuantityControllers = {};

  static const Color primaryColor = Color(0xFF5A8F7B);
  static const Color scaffoldBackgroundColor = Colors.white;

  @override
  void initState() {
    super.initState();
    _editableRequest = FoodRequest.fromJson(json.decode(json.encode({
      'RequestID': widget.foodRequest.requestId,
      'RequesterName': widget.foodRequest.requesterName,
      'RequesterPhone': widget.foodRequest.requesterPhone,
      'RequesterAddress': widget.foodRequest.requesterAddress,
      'RequesterEmail': widget.foodRequest.requesterEmail,
      'ReasonForRequest': widget.foodRequest.reasonForRequest,
      'PreferredPickupDateTime': widget.foodRequest.preferredPickupDateTime.toIso8601String(),
      'Status': widget.foodRequest.status,
      'RequestDate': widget.foodRequest.requestDate.toIso8601String(),
      'AdminNotes': widget.foodRequest.adminNotes,
      'items': widget.foodRequest.items.map((item) {
        if (item == null) return null;
        return {
          'RequestItemID': item.requestItemId,
          'item_name': item.itemName,
          'RequestedQuantity': item.requestedQuantity,
          'ApprovedQuantity': item.approvedQuantity,
          'ItemStatus': item.itemStatus,
          'unit': item.unit,
          'ExpiryDate': item.expiryDate?.toIso8601String(),
        };
      }).where((itemMap) => itemMap != null).toList(),
    })));

    _adminNotesController = TextEditingController(text: _editableRequest.adminNotes);

    // No need to initialize _approvedQuantityControllers here anymore
  }

  @override
  void dispose() {
    _adminNotesController.dispose();
    // _approvedQuantityControllers.forEach((_, controller) => controller.dispose()); // No longer needed
    super.dispose();
  }

  Future<void> _updateFoodRequest({required String newOverallStatus}) async {
    // Validate only admin notes if it had validators, quantity is handled by stepper
    // if (!_formKey.currentState!.validate()) {
    //   ScaffoldMessenger.of(context).showSnackBar(
    //     SnackBar(content: Text('Please correct errors in the form.'), backgroundColor: Colors.orange),
    //   );
    //   return;
    // }
    // _formKey.currentState!.save(); // Not strictly needed if reading directly from controllers/model

    setState(() { _isLoading = true; });

    _editableRequest.adminNotes = _adminNotesController.text;
    _editableRequest.status = newOverallStatus;

    // Item approved quantities are already updated in _editableRequest.items by QuantityStepper
    // Logic for item status based on approval
    for (var item in _editableRequest.items) {
      if (newOverallStatus == 'ReadyForPickup') {
        item.itemStatus = item.approvedQuantity > 0 ? 'Approved' : 'Rejected';
      } else if (newOverallStatus == 'RejectedByFoodBank' || newOverallStatus == 'CancelledByFoodBank') {
        item.itemStatus = 'Rejected';
      }
    }

    List<Map<String, dynamic>> itemsPayload = _editableRequest.items
        .map((item) => item.toJsonForUpdate())
        .toList();

    try {
      final response = await http.post(
        Uri.parse('${widget.baseAppUrl}foodbank/manage_food_request_details.php'),
        body: {
          'RequestID': _editableRequest.requestId.toString(),
          'FoodBankID': widget.foodbankId.toString(),
          'new_overall_status': newOverallStatus,
          'admin_notes': _editableRequest.adminNotes ?? '',
          'items_json': json.encode(itemsPayload),
        },
      ).timeout(const Duration(seconds: 20));

      if (!mounted) return;

      final responseBody = response.body;
      if (responseBody.trim().startsWith('<')) {
        print("HTML error: $responseBody");
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Server error during update. Check logs.'), backgroundColor: Colors.red),
          );
          setState(() { _isLoading = false; });
        }
        return;
      }
      final data = json.decode(responseBody);

      if (mounted) {
        if (data['status'] == 'success') {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(data['message'] ?? 'Request updated successfully!'), backgroundColor: Colors.green.shade700, duration: Duration(seconds: 2)),
          );
          Navigator.pop(context, true);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(data['message'] ?? 'Failed to update request.'), backgroundColor: Colors.red.shade600),
          );
        }
      }
    } catch (e) {
      if (!mounted) return;
      print("Error updating food request details: $e");
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('An error occurred: ${e.toString()}'), backgroundColor: Colors.red.shade600),
      );
    } finally {
      if (mounted) {
        setState(() { _isLoading = false; });
      }
    }
  }

  void _showConfirmationDialog({required String title, required String content, required String newStatus}) {
    if (_isLoading) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15.0)),
        title: Text(title, style: TextStyle(color: primaryColor, fontWeight: FontWeight.bold)),
        content: Text(content, style: TextStyle(fontSize: 15)),
        actionsPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text('Cancel', style: TextStyle(color: Colors.grey.shade700, fontWeight: FontWeight.w500))
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _updateFoodRequest(newOverallStatus: newStatus);
            },
            child: Text('Confirm', style: TextStyle(fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
                backgroundColor: primaryColor,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8.0)),
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10)
            ),
          ),
        ],
      ),
    );
  }


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text('Request ID: ${_editableRequest.requestId}', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        backgroundColor: primaryColor,
        elevation: 1.0,
        iconTheme: IconThemeData(color: Colors.white), // White back arrow
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: primaryColor))
          : SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Form( // Form key might still be useful if other fields need validation
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSectionTitle('Requester Information'),
              Card(
                elevation: 1.5,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                margin: EdgeInsets.symmetric(vertical: 8),
                child: Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: Column(
                    children: [
                      _buildInfoRow(Icons.person_outline, 'Name', _editableRequest.requesterName),
                      _buildInfoRow(Icons.phone_outlined, 'Phone', _editableRequest.requesterPhone),
                      _buildInfoRow(Icons.email_outlined, 'Email', _editableRequest.requesterEmail),
                      _buildInfoRow(Icons.home_outlined, 'Address', _editableRequest.requesterAddress, isExpandable: true),
                      if (_editableRequest.reasonForRequest != null && _editableRequest.reasonForRequest!.isNotEmpty)
                        _buildInfoRow(Icons.help_outline, 'Reason', _editableRequest.reasonForRequest!, isExpandable: true),
                    ],
                  ),
                ),
              ),
              _buildInfoRow(Icons.calendar_today_outlined, 'Preferred Pickup', _editableRequest.preferredPickupDateTime.toLocal().toString().substring(0, 16)),
              _buildInfoRow(Icons.info_outline, 'Current Status', _editableRequest.status, statusColor: _getStatusColor(_editableRequest.status), valueStyle: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),

              SizedBox(height: 20),
              _buildSectionTitle('Requested Items & Approval'),
              _editableRequest.items.isEmpty
                  ? Card(
                  elevation: 1.5,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  child: Padding(padding: EdgeInsets.all(16), child: Center(child: Text('No items listed for this request.')))
              )
                  : ListView.builder(
                shrinkWrap: true,
                physics: NeverScrollableScrollPhysics(),
                itemCount: _editableRequest.items.length,
                itemBuilder: (ctx, index) {
                  final item = _editableRequest.items[index];
                  return Card(
                    elevation: 1.5,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    margin: EdgeInsets.symmetric(vertical: 8.0),
                    child: Padding(
                      padding: const EdgeInsets.all(12.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item.itemName, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: primaryColor)),
                          SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Requested: ${item.requestedQuantity.toStringAsFixed(item.requestedQuantity.truncateToDouble() == item.requestedQuantity ? 0 : 1)} ${item.unit ?? ""}', style: TextStyle(fontSize: 15)),
                              if (item.expiryDate != null)
                                Text('Expires: ${item.expiryDate!.toLocal().toString().substring(0, 10)}', style: TextStyle(fontSize: 14, color: Colors.grey.shade700)),
                            ],
                          ),
                          SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Approve:', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                              QuantityStepper(
                                initialValue: item.approvedQuantity,
                                minValue: 0,
                                maxValue: item.requestedQuantity, // Max cannot exceed requested
                                unit: item.unit,
                                themeColor: primaryColor,
                                onChanged: (newValue) {
                                  setState(() {
                                    item.approvedQuantity = newValue;
                                  });
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),

              SizedBox(height: 20),
              _buildSectionTitle('Food Bank Notes'),
              TextFormField(
                controller: _adminNotesController,
                decoration: InputDecoration(
                  hintText: 'Add internal notes here (optional)...',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  filled: true,
                  fillColor: Colors.grey.shade100,
                  contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
                maxLines: 3,
                style: TextStyle(fontSize: 15),
              ),

              SizedBox(height: 30),
              _buildActionButtons(),
              SizedBox(height: 20), // Padding at the bottom
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActionButtons() {
    List<Widget> buttons = [];
    String currentStatus = _editableRequest.status.toLowerCase();
    bool canSave = currentStatus != 'collected' && currentStatus != 'cancelledbyuser' && currentStatus != 'rejectedbyfoodbank';


    if (canSave) { // Allow saving changes as long as it's not terminally completed/cancelled
      buttons.add(
          ElevatedButton.icon(
            icon: Icon(Icons.save_alt_outlined, size: 20),
            label: Text('Save Changes Only'),
            onPressed: () => _showConfirmationDialog(
                title: 'Save Changes',
                content: 'This will save approved quantities and admin notes. The overall request status will NOT change.',
                newStatus: _editableRequest.status
            ),
            style: ElevatedButton.styleFrom(
                minimumSize: Size(double.infinity, 48),
                backgroundColor: Colors.blueGrey.shade600,
                foregroundColor: Colors.white,
                textStyle: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))
            ),
          )
      );
      buttons.add(SizedBox(height: 12));
    }


    if (currentStatus == 'pending') {
      buttons.add(
          ElevatedButton.icon(
            icon: Icon(Icons.check_circle_outline, size: 20),
            label: Text('Approve for Pickup'),
            onPressed: () => _showConfirmationDialog(
                title: 'Approve Request',
                content: 'Confirm approval? This will set status to "ReadyForPickup" and notify the requester.',
                newStatus: 'ReadyForPickup'
            ),
            style: ElevatedButton.styleFrom(
                minimumSize: Size(double.infinity, 48),
                backgroundColor: primaryColor,
                foregroundColor: Colors.white,
                textStyle: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))
            ),
          )
      );
      buttons.add(SizedBox(height: 12));
      buttons.add(
          ElevatedButton.icon(
            icon: Icon(Icons.cancel_outlined, size: 20),
            label: Text('Reject Request'),
            onPressed: () => _showConfirmationDialog(
                title: 'Reject Request',
                content: 'Are you sure you want to reject this request? The requester may be notified.',
                newStatus: 'RejectedByFoodBank'
            ),
            style: ElevatedButton.styleFrom(
                minimumSize: Size(double.infinity, 48),
                backgroundColor: Colors.red.shade600,
                foregroundColor: Colors.white,
                textStyle: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))
            ),
          )
      );
    } else if (currentStatus == 'readyforpickup' || currentStatus == 'approvedbyfoodbank') {
      // Option to mark as collected
      buttons.add(
          ElevatedButton.icon(
            icon: Icon(Icons.inventory_2_outlined, size: 20),
            label: Text('Mark as Collected'),
            onPressed: () => _showConfirmationDialog(
                title: 'Confirm Collection',
                content: 'Has the requester collected the items?',
                newStatus: 'Collected'
            ),
            style: ElevatedButton.styleFrom(
                minimumSize: Size(double.infinity, 48),
                backgroundColor: Colors.green.shade700,
                foregroundColor: Colors.white,
                textStyle: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))
            ),
          )
      );
      buttons.add(SizedBox(height: 12));
      buttons.add(
          ElevatedButton.icon(
            icon: Icon(Icons.block_outlined, size: 20),
            label: Text('Cancel (No Show / Other)'),
            onPressed: () => _showConfirmationDialog(
                title: 'Cancel Approved Request',
                content: 'Cancel this request? (e.g., requester did not pick up). Requester may be notified.',
                newStatus: 'CancelledByFoodBank'
            ),
            style: ElevatedButton.styleFrom(
                minimumSize: Size(double.infinity, 48),
                backgroundColor: Colors.orange.shade800,
                foregroundColor: Colors.white,
                textStyle: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))
            ),
          )
      );
    }
    return Column(children: buttons);
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(top:16.0, bottom: 8.0),
      child: Text(title, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: primaryColor.withOpacity(0.9))),
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value, {Color? statusColor, TextStyle? valueStyle, bool isExpandable = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: Colors.grey.shade600),
          SizedBox(width: 12),
          Text('$label: ', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.black87)),
          Expanded(
              child: Text(
                value,
                style: valueStyle ?? TextStyle(fontSize: 15, color: statusColor ?? Colors.black54),
                softWrap: isExpandable, // Allow text to wrap if it's long
                overflow: isExpandable ? TextOverflow.visible : TextOverflow.ellipsis,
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