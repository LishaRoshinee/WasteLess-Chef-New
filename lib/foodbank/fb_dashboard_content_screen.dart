// lib/foodbank/fb_dashboard_content_screen.dart
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:waste_less_chef/foodbank/foodbank_session_manager.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

// The widget is now a StatefulWidget to manage the state of the fetched stats.
class FoodbankDashboardContentScreen extends StatefulWidget {
  final String? foodbankName;
  final String? email;

  const FoodbankDashboardContentScreen({
    super.key,
    this.foodbankName,
    this.email,
  });

  @override
  State<FoodbankDashboardContentScreen> createState() =>
      _FoodbankDashboardContentScreenState();
}

class _FoodbankDashboardContentScreenState
    extends State<FoodbankDashboardContentScreen> {
  // Define theme colors for consistency
  static const Color primaryColor = Color(0xFF5A8F7B);
  static const Color cardBackgroundColor = Colors.white;
  static const Color textColorPrimary = Colors.black87;
  static const Color textColorSecondary = Colors.black54;

  // State variables to hold the dashboard data and manage UI state.
  Map<String, dynamic>? _stats;
  bool _isLoading = true;
  String _errorMessage = '';
  String _baseAppUrl = '';
  int? _foodbankId;

  @override
  void initState() {
    super.initState();
    _initializeAndFetchStats();
  }

  /// Loads configuration and Foodbank ID before fetching stats.
  Future<void> _initializeAndFetchStats() async {
    await _loadConfig();
    _foodbankId = await FoodbankSessionManager.getFoodbankId();
    if (mounted && _foodbankId != null && _baseAppUrl.isNotEmpty) {
      await _fetchDashboardStats();
    } else {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = _foodbankId == null
              ? "Could not identify the logged-in foodbank."
              : "App configuration error. Please restart.";
        });
      }
    }
  }

  /// Loads the server URL from the .env file.
  Future<void> _loadConfig() async {
    if (!dotenv.isInitialized) {
      await dotenv.load(fileName: ".env");
    }
    final env = dotenv.env['ENVIRONMENT'];
    final serverIp =
    env == 'dev' ? dotenv.env['DB_HOST_EMU'] : dotenv.env['DB_HOST_IP'];
    if (mounted && serverIp != null && serverIp.isNotEmpty) {
      _baseAppUrl = 'http://$serverIp/waste_less_chef/';
    }
  }

  /// Fetches dashboard statistics from the server.
  Future<void> _fetchDashboardStats() async {
    if (_foodbankId == null || _baseAppUrl.isEmpty || !mounted) return;

    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    String apiUrl =
        '${_baseAppUrl}foodbank/get_foodbank_stats.php?foodbank_id=$_foodbankId';

    try {
      final response =
      await http.get(Uri.parse(apiUrl)).timeout(const Duration(seconds: 15));

      if (!mounted) return;

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['success'] == true && data['stats'] != null) {
          setState(() {
            _stats = data['stats'];
            _isLoading = false;
          });
        } else {
          setState(() {
            _isLoading = false;
            _errorMessage = data['message'] ?? 'Failed to load statistics.';
          });
        }
      } else {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Server Error: ${response.statusCode}';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'An error occurred. Please check your connection.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _fetchDashboardStats,
      color: primaryColor,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16.0, 24.0, 16.0, 16.0),
        children: [
          _buildWelcomeCard(context),
          const SizedBox(height: 24),
          Text(
            "Dashboard Overview",
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
              color: textColorPrimary,
            ),
          ),
          const SizedBox(height: 16),
          _buildStatsSection(),
        ],
      ),
    );
  }

  Widget _buildWelcomeCard(BuildContext context) {
    return Card(
      elevation: 2,
      color: cardBackgroundColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 24.0),
        child: Row(
          children: [
            CircleAvatar(
              radius: 30,
              backgroundColor: primaryColor.withOpacity(0.1),
              child:
              const Icon(Icons.storefront_outlined, size: 30, color: primaryColor),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Welcome back,',
                      style: TextStyle(fontSize: 17, color: textColorSecondary)),
                  const SizedBox(height: 2),
                  Text(
                    widget.foodbankName ?? 'Foodbank User',
                    style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: textColorPrimary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (widget.email != null && widget.email!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4.0),
                      child: Text(widget.email!,
                          style: TextStyle(fontSize: 13, color: Colors.grey[600])),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Builds the statistics section based on the current state (loading, error, or success).
  Widget _buildStatsSection() {
    if (_isLoading) {
      return const Center(
          heightFactor: 5,
          child: CircularProgressIndicator(color: primaryColor));
    }

    if (_errorMessage.isNotEmpty) {
      return Card(
        color: Colors.red[50],
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            children: [
              Icon(Icons.error_outline, color: Colors.red[700], size: 30),
              const SizedBox(height: 8),
              Text(
                'Could Not Load Stats',
                style: TextStyle(
                    fontWeight: FontWeight.bold, color: Colors.red[800]),
              ),
              const SizedBox(height: 4),
              Text(
                _errorMessage,
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.red[700]),
              ),
            ],
          ),
        ),
      );
    }

    if (_stats == null) {
      return const Center(child: Text('No statistics available.'));
    }

    return GridView.count(
      crossAxisCount: 2,
      crossAxisSpacing: 12,
      mainAxisSpacing: 12,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      children: [
        _buildStatCard(
          icon: Icons.check_circle_outline,
          label: 'Completed Donations',
          value: _stats!['totalCompletedDonations'].toString(),
          color: Colors.green.shade600,
        ),
        _buildStatCard(
          icon: Icons.hourglass_top_rounded,
          label: 'Ongoing Donations',
          value: _stats!['pendingDonations'].toString(),
          color: Colors.orange.shade700,
        ),
        _buildStatCard(
          icon: Icons.shopping_bag_outlined,
          label: 'Total Items Received',
          value: (_stats!['totalItemsReceived'] as num).toInt().toString(),
          color: Colors.blue.shade600,
        ),
        _buildStatCard(
          icon: Icons.people_alt_outlined,
          label: 'Unique Donors',
          value: _stats!['uniqueDonors'].toString(),
          color: Colors.purple.shade500,
        ),
      ],
    );
  }

  /// A reusable widget to create a styled card for each statistic.
  Widget _buildStatCard(
      {required IconData icon,
        required String label,
        required String value,
        required Color color}) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 28, color: color),
            const Spacer(),
            Text(
              value,
              style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.bold,
                color: textColorPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: const TextStyle(fontSize: 13, color: textColorSecondary),
              maxLines: 2,
            ),
          ],
        ),
      ),
    );
  }
}