// rider/rider_earnings_screen.dart
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:waste_less_chef/rider/rider_session_manager.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'rider_paypal_email_screen.dart';

class RiderEarningsScreen extends StatefulWidget {
  const RiderEarningsScreen({super.key});

  @override
  State<RiderEarningsScreen> createState() => _RiderEarningsScreenState();
}

class _RiderEarningsScreenState extends State<RiderEarningsScreen> {
  // ... (All state variables and initState/dispose methods remain the same)
  bool _isLoading = true;
  String _errorMessage = '';
  String _walletBalance = '0.00';
  List<Map<String, dynamic>> _transactions = [];
  Map<String, dynamic>? _riderDetails;
  String _baseAppUrl = '';
  bool _isProcessingWithdrawal = false;
  final TextEditingController _withdrawalController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  static const Color primaryColor = Color(0xFF5A8F7B);
  static const Color accentColor = Color(0xFF4A7C6A);
  static const Color textColorPrimary = Colors.black87;
  static const Color textColorSecondary = Colors.black54;
  static const Color errorColor = Colors.redAccent;
  static const Color successColor = Colors.green;

  @override
  void initState() { super.initState(); _loadData(); }
  @override
  void dispose() { _withdrawalController.dispose(); _passwordController.dispose(); super.dispose(); }

  // --- (All data fetching logic like _loadData, _fetchRiderData, _submitPayoutRequest remains the same) ---
  Future<void> _loadData() async { if (mounted) setState(() { _isLoading = true; _errorMessage = ''; }); try { if (!dotenv.isInitialized) await dotenv.load(fileName: ".env"); final env = dotenv.env['ENVIRONMENT']; final serverIp = env == 'dev' ? dotenv.env['DB_HOST_EMU'] : dotenv.env['DB_HOST_IP']; if (serverIp == null || serverIp.isEmpty) throw Exception("App configuration error: Server IP not found."); _baseAppUrl = 'http://$serverIp/waste_less_chef/'; final riderId = await RiderSessionManager.getRiderId(); if (riderId == null) throw Exception("Session expired. Please log in again."); await _fetchRiderData(riderId); } catch (e) { if (mounted) setState(() => _errorMessage = e.toString().replaceFirst('Exception: ', '')); } finally { if (mounted) setState(() => _isLoading = false); } }
  Future<void> _fetchRiderData(int riderId) async { final String apiUrl = '${_baseAppUrl}rider/get_rider_earnings.php?rider_id=$riderId'; final response = await http.get(Uri.parse(apiUrl)).timeout(const Duration(seconds: 15)); if (response.statusCode == 200 && (response.headers['content-type']?.contains('application/json') ?? false)) { final data = json.decode(response.body); if (data['success'] == true) { if (mounted) setState(() { _walletBalance = data['balance']?.toString() ?? '0.00'; _transactions = List<Map<String, dynamic>>.from(data['transactions'] ?? []); _riderDetails = Map<String, dynamic>.from(data['details'] ?? {}); _errorMessage = ''; }); } else { throw Exception(data['message'] ?? 'Failed to load earnings from server.'); } } else { throw Exception('Server Error (${response.statusCode}) while fetching earnings.'); } }
  Future<void> _submitPayoutRequest(double amount, String password) async { final riderId = await RiderSessionManager.getRiderId(); if (riderId == null || !mounted) return; setState(() => _isProcessingWithdrawal = true); final String apiUrl = '${_baseAppUrl}rider/request_payout.php'; try { final response = await http.post(Uri.parse(apiUrl), headers: {'Content-Type': 'application/json; charset=UTF-8'}, body: json.encode({'rider_id': riderId.toString(), 'amount': amount.toString(), 'password': password})); if (mounted) { final data = json.decode(response.body); _showSnackBar(data['message'] ?? 'An unknown error occurred.', isError: data['success'] != true); if (data['success'] == true) _loadData(); } } catch (e) { if (mounted) _showSnackBar('A network error occurred: ${e.toString()}', isError: true); } finally { if (mounted) setState(() => _isProcessingWithdrawal = false); } }
  void _navigateToPayPalEmailScreen() async { final result = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => RiderPayPalEmailScreen(currentPayPalEmail: _riderDetails?['PayPalEmail']))); if (result == true) { _loadData(); } }

  void _handleWithdrawal() {
    final String? payPalEmail = _riderDetails?['PayPalEmail'];
    // --- MODIFIED FOR RM ---
    if ((double.tryParse(_walletBalance) ?? 0) < 1.00) {
      _showSnackBar('Minimum withdrawal amount is RM1.00.', isError: true);
      return;
    }
    if (payPalEmail == null || payPalEmail.isEmpty) {
      _showSetupPayPalDialog();
    } else {
      _showWithdrawalDialog();
    }
  }

  // --- (All dialogs and UI build methods will be below, with modifications) ---
  void _showSetupPayPalDialog() { showDialog(context: context, builder: (ctx) => AlertDialog(title: const Text('PayPal Email Required'), content: const Text('To withdraw your earnings, you need to set up your PayPal payout email first.'), actions: [ TextButton(child: const Text('Cancel'), onPressed: () => Navigator.of(ctx).pop()), ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: primaryColor, foregroundColor: Colors.white), child: const Text('Set Up Now'), onPressed: () { Navigator.of(ctx).pop(); _navigateToPayPalEmailScreen(); }, ) ], ), ); }

  @override
  Widget build(BuildContext context) { return Scaffold(backgroundColor: Colors.grey[100], body: AbsorbPointer(absorbing: _isProcessingWithdrawal, child: Opacity(opacity: _isProcessingWithdrawal ? 0.5 : 1.0, child: RefreshIndicator(onRefresh: _loadData, color: primaryColor, child: _buildBody())))); }
  Widget _buildBody() { if (_isLoading) return const Center(child: CircularProgressIndicator(color: primaryColor)); if (_errorMessage.isNotEmpty) { return LayoutBuilder(builder: (context, constraints) => SingleChildScrollView(physics: const AlwaysScrollableScrollPhysics(), child: ConstrainedBox(constraints: BoxConstraints(minHeight: constraints.maxHeight), child: _buildErrorState()))); } return ListView(padding: const EdgeInsets.all(12.0), children: _buildContentList()); }
  List<Widget> _buildContentList() { return [ _buildBalanceHeader(), const SizedBox(height: 12), _buildPayoutInfo(), const SizedBox(height: 16), Padding(padding: const EdgeInsets.only(left: 4.0, bottom: 8.0), child: Text('Transaction History', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold))), if (_transactions.isEmpty) _buildEmptyState() else ..._transactions.map((t) => _buildTransactionTile(t)), ]; }

  Widget _buildBalanceHeader() {
    return Card(
      elevation: 4.0, shadowColor: primaryColor.withOpacity(0.3),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15.0)),
      child: Container(
        padding: const EdgeInsets.all(20.0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(15.0),
          gradient: LinearGradient(colors: [primaryColor, accentColor], begin: Alignment.topLeft, end: Alignment.bottomRight),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Available Balance', style: TextStyle(fontSize: 18, color: Colors.white70)),
            const SizedBox(height: 8),
            // --- MODIFIED FOR RM ---
            Text('RM${double.tryParse(_walletBalance)?.toStringAsFixed(2) ?? '0.00'}', style: const TextStyle(fontSize: 44, fontWeight: FontWeight.bold, color: Colors.white, letterSpacing: 1.2)),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _handleWithdrawal,
                icon: const Icon(Icons.paypal_outlined, color: Colors.white),
                label: const Text('Withdraw with PayPal', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12), side: const BorderSide(color: Colors.white, width: 1.5), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
              ),
            )
          ],
        ),
      ),
    );
  }

  Widget _buildPayoutInfo() { final String payPalEmail = _riderDetails?['PayPalEmail'] ?? ''; final bool isEmailSet = payPalEmail.isNotEmpty; return Card(elevation: 2, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)), child: ListTile(leading: Icon(Icons.paypal, color: primaryColor, size: 30), title: Text(isEmailSet ? 'PayPal Payout Email' : 'Set Up Payout Email', style: const TextStyle(fontWeight: FontWeight.w600)), subtitle: Text(isEmailSet ? payPalEmail : 'Tap to add your PayPal email'), trailing: const Icon(Icons.chevron_right, color: textColorSecondary), onTap: _navigateToPayPalEmailScreen)); }

  void _showWithdrawalDialog() {
    _withdrawalController.clear();
    _passwordController.clear();
    final currentBalance = double.tryParse(_walletBalance) ?? 0.0;
    final payPalEmail = _riderDetails?['PayPalEmail'] as String?;

    showDialog(
      context: context,
      builder: (BuildContext ctx) {
        return AlertDialog(
          title: const Text('Request PayPal Payout'),
          content: SingleChildScrollView(
            child: ListBody(
              children: [
                const Text("Your payout will be sent to:", style: TextStyle(color: textColorSecondary)),
                Text(payPalEmail ?? "N/A", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                const SizedBox(height: 20),
                // --- MODIFIED FOR RM ---
                Text("Available Balance: RM${currentBalance.toStringAsFixed(2)}", style: const TextStyle(color: textColorSecondary)),
                const SizedBox(height: 16),
                // --- MODIFIED FOR RM ---
                TextField(controller: _withdrawalController, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Amount to Withdraw', prefixText: 'RM ', border: OutlineInputBorder())),
                const SizedBox(height: 16),
                TextField(controller: _passwordController, obscureText: true, decoration: const InputDecoration(labelText: 'Confirm with Password', border: OutlineInputBorder())),
              ],
            ),
          ),
          actions: [
            TextButton(child: const Text('Cancel'), onPressed: () => Navigator.of(ctx).pop()),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: primaryColor, foregroundColor: Colors.white),
              child: const Text('Submit Request'),
              onPressed: () {
                final double? amount = double.tryParse(_withdrawalController.text);
                if (amount == null || amount <= 0) _showSnackBar('Please enter a valid amount.', isError: true);
                else if (amount > currentBalance) _showSnackBar('Withdrawal amount cannot exceed your balance.', isError: true);
                else if (_passwordController.text.isEmpty) _showSnackBar('Please enter your password to confirm.', isError: true);
                else { Navigator.of(ctx).pop(); _submitPayoutRequest(amount, _passwordController.text); }
              },
            ),
          ],
        );
      },
    );
  }

  void _showSnackBar(String message, {bool isError = false}) { if (!mounted) return; ScaffoldMessenger.of(context).hideCurrentSnackBar(); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), backgroundColor: isError ? errorColor : successColor, behavior: SnackBarBehavior.floating, margin: const EdgeInsets.all(10), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)))); }
  Widget _buildErrorState() { return Container(padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 40.0), child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [const Icon(Icons.error_outline, size: 70, color: Colors.red), const SizedBox(height: 20), const Text('Something Went Wrong', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)), const SizedBox(height: 8), Padding(padding: const EdgeInsets.symmetric(horizontal: 16.0), child: Text(_errorMessage, textAlign: TextAlign.center, style: TextStyle(color: Colors.red.shade700, fontSize: 15, height: 1.4))), const SizedBox(height: 20), ElevatedButton.icon(icon: const Icon(Icons.refresh, color: Colors.white), label: const Text('Try Again', style: TextStyle(color: Colors.white)), style: ElevatedButton.styleFrom(backgroundColor: primaryColor, padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12)), onPressed: _loadData)]));}

  Widget _buildTransactionTile(Map<String, dynamic> transaction) {
    final bool isCredit = (double.tryParse(transaction['Amount'].toString()) ?? 0) >= 0;
    final String type = transaction['TransactionType'] ?? 'Transaction';
    IconData iconData; Color iconColor;
    final DateTime? transactionDate = DateTime.tryParse(transaction['TransactionDate'] ?? '');
    final String formattedDate = transactionDate != null ? DateFormat('MMM dd, yyyy - hh:mm a').format(transactionDate.toLocal()) : 'Invalid Date';
    switch (type.toLowerCase()) {
      case 'tip': iconData = Icons.card_giftcard; iconColor = Colors.amber.shade700; break;
      case 'deliveryfee': iconData = Icons.local_shipping; iconColor = Colors.blue.shade600; break;
      case 'withdrawal': iconData = Icons.paypal; iconColor = Colors.blue.shade800; break;
      default: iconData = Icons.receipt_long; iconColor = Colors.grey.shade600;
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 1, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: ListTile(
        leading: CircleAvatar(backgroundColor: iconColor.withOpacity(0.1), child: Icon(iconData, color: iconColor)),
        title: Text(transaction['Description'] ?? type, style: const TextStyle(fontWeight: FontWeight.w600, color: textColorPrimary, fontSize: 15)),
        subtitle: Text(formattedDate, style: const TextStyle(color: textColorSecondary, fontSize: 13)),
        // --- MODIFIED FOR RM ---
        trailing: Text(
          '${isCredit ? '+' : '-'}RM${(double.tryParse(transaction['Amount'].toString())?.abs() ?? 0).toStringAsFixed(2)}',
          style: TextStyle(color: isCredit ? successColor : errorColor, fontWeight: FontWeight.bold, fontSize: 16),
        ),
      ),
    );
  }

  Widget _buildEmptyState() { return Container(padding: EdgeInsets.only(top: MediaQuery.of(context).size.height * 0.1), child: Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.history_toggle_off, size: 70, color: Colors.grey[400]), const SizedBox(height: 20), const Text('No Transactions Yet', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)), const SizedBox(height: 8), Text('Your earnings, tips, and withdrawals will appear here.', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: Colors.grey[600]))]))); }
}