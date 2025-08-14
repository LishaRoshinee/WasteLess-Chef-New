// lib/foodbank/fb_wallet_screen.dart

import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:another_flushbar/flushbar.dart';
import 'package:flutter_paypal_payment/flutter_paypal_payment.dart';

class FbWalletScreen extends StatefulWidget {
  final int? foodbankId;
  final String baseAppUrl;

  const FbWalletScreen({
    super.key,
    required this.foodbankId,
    required this.baseAppUrl,
  });

  @override
  State<FbWalletScreen> createState() => _FbWalletScreenState();
}

class _FbWalletScreenState extends State<FbWalletScreen> {
  bool _isLoading = true;
  bool _isProcessingPayment = false;
  String _errorMessage = '';
  List<Map<String, dynamic>> _transactions = [];
  String _walletBalance = '0.00';
  final TextEditingController _topUpController = TextEditingController();
  final String _paypalClientId = 'ASsNm4gWUjq9o0vobHje6otZErMiENVI5jlmHv3UgyVbhC_SgWhgObxY-VQ1jYT23_VNVIc9PxLahBuU';
  final String _paypalSecretKey = 'EKvvFbzzJN3WY1F9wgFERFjRsWEgUUkTRML2yxlxMN7ZpJfPOiNzfwYEBJGcyVaHtjy-WkxRT_vcft8G';
  static const Color primaryColor = Color(0xFF5A8F7B);
  static const Color accentColor = Color(0xFF4A7C6A);


  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  Future<void> _loadInitialData() async {
    if (widget.foodbankId != null) {
      await _fetchWalletDetails();
    } else {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = "Foodbank ID not available. Cannot load wallet.";
      });
    }
  }

  Future<void> _fetchWalletDetails() async {
    if (!mounted) return;
    setState(() => _isLoading = true);

    final String apiUrl = '${widget.baseAppUrl}foodbank/get_wallet_details.php?foodbank_id=${widget.foodbankId}';

    try {
      final response = await http.get(Uri.parse(apiUrl));
      if (mounted) {
        if (response.headers['content-type']?.contains('application/json') ?? false) {
          final data = json.decode(response.body);
          setState(() {
            _walletBalance = data['balance']?.toString() ?? '0.00';
            _transactions = List<Map<String, dynamic>>.from(data['transactions'] ?? []);
            _errorMessage = '';
          });
        } else {
          _errorMessage = 'Server returned an invalid response. Check the URL path and server logs.';
          print("Error: Server response for get_wallet_details is not JSON. Body: ${response.body}");
        }
      }
    } catch (e) {
      if (mounted) {
        _errorMessage = 'A network error occurred: $e';
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showTopUpDialog() {
    _topUpController.clear();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Top Up Wallet'),
        content: TextField(
          controller: _topUpController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            // --- MODIFIED FOR MYR ---
            labelText: 'Amount (MYR)',
            border: OutlineInputBorder(),
            // Using a Text prefix for RM is a standard UI pattern
            prefixText: 'RM ',
          ),
        ),
        actions: [
          TextButton(
            child: const Text('Cancel'),
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          ElevatedButton(
            child: const Text('Proceed to PayPal'),
            style: ElevatedButton.styleFrom(
              backgroundColor: primaryColor,
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              final double? amount = double.tryParse(_topUpController.text);
              if (amount != null && amount > 0.99) {
                Navigator.of(ctx).pop();
                _initiatePayPalPayment(amount);
              } else {
                // --- MODIFIED FOR MYR ---
                _showFlushbar('Please enter a valid amount (RM1.00 or more).', Colors.redAccent);
              }
            },
          ),
        ],
      ),
    );
  }

  Future<void> _recordPayment({
    required String transactionId,
    required String amount,
  }) async {
    if (mounted) {
      setState(() => _isProcessingPayment = true);
    }

    final String recordUrl = '${widget.baseAppUrl}paypal/record_payment.php';

    try {
      final response = await http.post(
        Uri.parse(recordUrl),
        headers: {'Content-Type': 'application/json; charset=UTF-8'},
        body: json.encode({
          'foodbank_id': widget.foodbankId.toString(),
          'transaction_id': transactionId,
          'amount': amount,
        }),
      );

      if(mounted) Flushbar().dismiss();

      if (response.headers['content-type']?.contains('application/json') ?? false) {
        if (mounted) {
          final data = json.decode(response.body);
          final message = data['message'] ?? 'An unknown error occurred.';
          final color = data['success'] == true ? Colors.green : Colors.red;
          _showFlushbar(message, color);
          if (data['success'] == true) {
            _loadInitialData();
          }
        }
      } else {
        if(mounted) {
          _showFlushbar('Critical server error: The URL path may be wrong.', Colors.red);
          print("Server returned non-JSON response: ${response.body}");
        }
      }
    } catch (e) {
      if (mounted) {
        Flushbar().dismiss();
        _showFlushbar('A network error occurred while recording the transaction.', Colors.red);
        print("Error in _recordPayment: $e");
      }
    } finally {
      if (mounted) setState(() => _isProcessingPayment = false);
    }
  }

  void _initiatePayPalPayment(double amount) {
    if (widget.foodbankId == null) return;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (BuildContext context) => PaypalCheckoutView(
          sandboxMode: true,
          clientId: _paypalClientId,
          secretKey: _paypalSecretKey,
          transactions: [
            {
              "amount": {
                "total": amount.toStringAsFixed(2),
                // This is already correct
                "currency": "MYR",
              },
              "description": "Wallet Top-Up for Foodbank #${widget.foodbankId}.",
            }
          ],
          note: "Contact support@yourapp.com for any issues.",
          onSuccess: (dynamic results) {
            final Map<String, dynamic> typedResults = Map<String, dynamic>.from(results as Map);
            print("--- PayPal Success Response ---");
            print(json.encode(typedResults));

            final data = typedResults["data"];
            if (data != null && data is Map) {
              final String? transactionId = data['id'];
              final String? finalAmount = data['transactions']?[0]?['amount']?['total'];
              if (transactionId != null && finalAmount != null) {
                Navigator.pop(context);
                _recordPayment(transactionId: transactionId, amount: finalAmount);
              } else {
                Navigator.pop(context);
                _showFlushbar("Payment approved, but essential details were missing.", Colors.red);
              }
            } else {
              Navigator.pop(context);
              _showFlushbar("Payment approved, but the response data format was invalid.", Colors.red);
            }
          },
          onError: (error) {
            Navigator.pop(context);
            _showFlushbar("An error occurred during payment: $error", Colors.red);
          },
          onCancel: () {
            Navigator.pop(context);
            _showFlushbar("Payment was cancelled.", Colors.orange);
          },
        ),
      ),
    );
  }

  void _showFlushbar(String message, Color color, {bool showProgress = false}) {
    if (!context.mounted) return;
    Flushbar(
      message: message,
      duration: showProgress ? null : const Duration(seconds: 4),
      flushbarPosition: FlushbarPosition.TOP,
      backgroundColor: color,
      margin: const EdgeInsets.all(10),
      borderRadius: BorderRadius.circular(8),
      isDismissible: !showProgress,
      showProgressIndicator: showProgress,
      progressIndicatorBackgroundColor: Colors.white,
    ).show(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[200],
      body: AbsorbPointer(
        absorbing: _isProcessingPayment,
        child: RefreshIndicator(
          onRefresh: _loadInitialData,
          color: primaryColor,
          child: Opacity(
            opacity: _isProcessingPayment ? 0.5 : 1.0,
            child: ListView(
              padding: const EdgeInsets.all(16.0),
              children: [
                _buildWalletHeader(),
                const SizedBox(height: 24),
                Text('Transaction History', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                _buildTransactionList(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWalletHeader() {
    return Card(
      elevation: 8.0,
      shadowColor: primaryColor.withOpacity(0.3),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15.0)),
      child: Container(
        padding: const EdgeInsets.all(24.0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(15.0),
          gradient: LinearGradient(
            colors: [primaryColor, accentColor],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Current Balance', style: TextStyle(fontSize: 18, color: Colors.white70)),
            const SizedBox(height: 8),
            _isLoading
                ? const Center(child: CircularProgressIndicator(color: Colors.white))
                : Text(
              // --- MODIFIED FOR MYR ---
              'RM${double.tryParse(_walletBalance)?.toStringAsFixed(2) ?? '0.00'}',
              style: const TextStyle(
                fontSize: 44,
                fontWeight: FontWeight.bold,
                color: Colors.white,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _showTopUpDialog,
                icon: const Icon(Icons.add_circle, color: Colors.white),
                label: const Text('Top Up Wallet',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  side: const BorderSide(color: Colors.white, width: 1.5),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            )
          ],
        ),
      ),
    );
  }

  Widget _buildTransactionList() {
    if (_isLoading && _transactions.isEmpty) {
      return const Center(
          child: Padding(
            padding: EdgeInsets.all(32.0),
            child: CircularProgressIndicator(color: primaryColor),
          ));
    }
    if (_errorMessage.isNotEmpty) {
      return _buildErrorState();
    }
    if (_transactions.isEmpty) {
      return _buildEmptyState();
    }
    return Column(
        children: _transactions.map((transaction) => _buildTransactionTile(transaction)).toList());
  }

  Widget _buildTransactionTile(Map<String, dynamic> transaction) {
    final double amount = double.tryParse(transaction['Amount'].toString()) ?? 0;
    final bool isCredit = amount >= 0;
    final String type = transaction['TransactionType'] ?? 'Transaction';
    IconData iconData;
    Color iconColor;
    switch (type.toLowerCase()) {
      case 'topup':
        iconData = Icons.add_circle_outline;
        iconColor = Colors.green.shade700;
        break;
      case 'tipgiven':
        iconData = Icons.card_giftcard_outlined;
        iconColor = Colors.orange.shade800;
        break;
      default:
        iconData = Icons.receipt_long_outlined;
        iconColor = Colors.grey.shade600;
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: ListTile(
        leading: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: iconColor.withOpacity(0.1), shape: BoxShape.circle),
            child: Icon(iconData, color: iconColor)),
        title: Text(transaction['Description'] ?? type,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
        subtitle:
        Text(DateFormat('MMM dd, yyyy  hh:mm a').format(DateTime.parse(transaction['TransactionDate']).toLocal())),
        trailing: Text(
          // --- MODIFIED FOR MYR ---
            '${isCredit ? '+' : ''}RM${amount.abs().toStringAsFixed(2)}',
            style: TextStyle(
                color: isCredit ? Colors.green.shade700 : Colors.red.shade700,
                fontWeight: FontWeight.bold,
                fontSize: 16)),
      ),
    );
  }

  Widget _buildEmptyState() { return Container(padding: const EdgeInsets.symmetric(vertical: 60), child: Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.history_toggle_off, size: 70, color: Colors.grey[400]), const SizedBox(height: 20), const Text('No Transactions Yet', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)), const SizedBox(height: 8), Text('Your top-ups and tips will appear here.', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: Colors.grey[600]))]))); }
  Widget _buildErrorState() { return Container(padding: const EdgeInsets.symmetric(vertical: 60), child: Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.error_outline_rounded, size: 70, color: Colors.red.shade400), const SizedBox(height: 20), const Text('Something Went Wrong', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)), const SizedBox(height: 8), Padding(padding: const EdgeInsets.symmetric(horizontal: 16.0), child: Text(_errorMessage, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: Colors.red.shade700))), const SizedBox(height: 20), ElevatedButton.icon(icon: const Icon(Icons.refresh, color: Colors.white), label: const Text('Try Again', style: TextStyle(color: Colors.white)), style: ElevatedButton.styleFrom(backgroundColor: primaryColor, padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10)), onPressed: _loadInitialData)]))); }
}