import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:waste_less_chef/badge_model.dart';
import 'package:waste_less_chef/session_manager.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

class RewardsPage extends StatefulWidget {
  static const routeName = '/rewards';

  const RewardsPage({super.key});

  @override
  State<RewardsPage> createState() => _RewardsPageState();

  // MOVED STATIC METHODS HERE - This is the key change
  static Future<String?> _getServerUrlForStatic() async {
    String serverBaseUrl = "";
    if (!dotenv.isInitialized) {
      try {
        await dotenv.load(fileName: ".env");
      } catch (e) {
        print("RewardsPage._getServerUrlForStatic: Error loading .env file: $e");
        return null;
      }
    }

    if (dotenv.isInitialized) {
      final env = dotenv.env['ENVIRONMENT']; // 'dev' or 'prod'
      final serverIp = env == 'dev'
          ? dotenv.env['DB_HOST_EMU']  // For emulator
          : dotenv.env['DB_HOST_IP'];  // For physical device or production IP

      if (serverIp != null && serverIp.isNotEmpty) {
        String tempUrl = 'http://$serverIp/waste_less_chef'; // MATCH THIS TO YOUR API FOLDER
        serverBaseUrl = tempUrl.endsWith('/') ? tempUrl : '$tempUrl/'; // Ensure it ends with a slash
      } else {
        print("RewardsPage._getServerUrlForStatic: Server IP not found in .env for ENVIRONMENT '$env'.");
        return null; // Critical: return null if IP is not found
      }
    } else {
      print("RewardsPage._getServerUrlForStatic: Dotenv not initialized. Cannot load server configuration.");
      return null; // Critical: return null if dotenv is not initialized
    }
    return serverBaseUrl;
  }

  static Future<void> awardPoints(
      BuildContext context,
      int userId,
      String actionType,
      int points,
      {int? relatedId}
      ) async {
    // Use the class-level static method to get the URL
    String? serverUrl = await _getServerUrlForStatic(); // No 'RewardsPage.' prefix needed as it's in the same class

    if (serverUrl == null || serverUrl.isEmpty) {
      if (context.mounted) { // Check if context is still valid
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Server configuration error for rewards.")));
      }
      return;
    }

    try {
      final Uri apiUrl = Uri.parse('${serverUrl}rewards/award_points.php');
      print("Awarding points via: $apiUrl for UserID: $userId, Action: $actionType, Points: $points, RelatedID: $relatedId");

      final response = await http.post(
        apiUrl,
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'user_id': userId,
          'action_type': actionType,
          'points': points,
          if (relatedId != null) 'related_id': relatedId,
        }),
      ).timeout(const Duration(seconds:15));

      if (!context.mounted) return; // Check context again after await

      if (response.statusCode == 200) {
        final responseBody = response.body;
        if (responseBody.trim().startsWith('<')) { // Check for HTML error response
          print("HTML error from award_points: ${responseBody.substring(0, (responseBody.length > 200 ? 200 : responseBody.length))}");
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Server error (HTML) awarding points.')));
          return;
        }
        final data = json.decode(responseBody);
        if (data['success'] == true) {
          String message = "You've earned $points points!";
          if (data['newly_earned_badges'] != null && (data['newly_earned_badges'] as List).isNotEmpty) {
            final newBadges = (data['newly_earned_badges'] as List);
            message += " You also earned ${newBadges.length} new badge(s)!";
          }
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(data['message'] ?? 'Failed to award points.')));
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Error awarding points: ${response.statusCode}')));
      }
    } catch (e) {
      print("Error in awardPoints: $e");
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('An error occurred while awarding points: $e')));
      }
    }
  }
}

class _RewardsPageState extends State<RewardsPage> {
  bool _isLoading = true;
  String? _errorMessage;
  int _currentPoints = 0;
  List<BadgeModel> _earnedBadges = [];
  List<BadgeModel> _allMilestoneBadges = [];
  int? _userId;
  String _serverBaseUrl = ""; // This is for the instance methods of _RewardsPageState

  @override
  void initState() {
    super.initState();
    _loadConfigAndFetchRewards();
  }

  Future<void> _loadConfigAndFetchRewards() async {
    await _loadEnvForState(); // Use a distinct _loadEnv for the state instance
    if (!mounted) return;

    if (_userId == null || _serverBaseUrl.isEmpty) {
      setState(() {
        _isLoading = false;
        _errorMessage = _userId == null
            ? "User not identified. Please log in again to see rewards."
            : "App configuration error. Cannot fetch rewards.";
      });
      return;
    }
    await _fetchRewardsData();
  }

  // This _loadEnv is for the state instance, to populate _userId and _serverBaseUrl
  Future<void> _loadEnvForState() async {
    String? userIdStr = SessionManager.getUserId();
    if (userIdStr != null && userIdStr.isNotEmpty) {
      _userId = int.tryParse(userIdStr);
    } else {
      _userId = null;
    }

    if (!dotenv.isInitialized) {
      try {
        await dotenv.load(fileName: ".env");
      } catch (e) {
        print("RewardsPage State: Error loading .env file: $e");
      }
    }

    if (dotenv.isInitialized) {
      final env = dotenv.env['ENVIRONMENT'];
      final serverIp = env == 'dev'
          ? dotenv.env['DB_HOST_EMU']
          : dotenv.env['DB_HOST_IP'];

      if (serverIp != null && serverIp.isNotEmpty) {
        String tempUrl = 'http://$serverIp/waste_less_chef';
        _serverBaseUrl = tempUrl.endsWith('/') ? tempUrl : '$tempUrl/';
      } else {
        print(
            "RewardsPage State: Server IP not found in .env for ENVIRONMENT '$env'.");
        // _serverBaseUrl will remain empty, and error will be shown in UI
      }
    } else {
      print(
          "RewardsPage State: Dotenv not initialized. Cannot load server configuration.");
      // _serverBaseUrl will remain empty
    }
  }

  Future<void> _fetchRewardsData() async {
    if (_userId == null) {
      if (mounted) setState(() {
        _isLoading = false;
        _errorMessage = "User ID not found.";
      });
      return;
    }
    // _serverBaseUrl is populated by _loadEnvForState
    if (_serverBaseUrl.isEmpty) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = "Server URL not configured. Cannot fetch rewards.";
        });
      }
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final Uri apiUrl = Uri.parse(
          '${_serverBaseUrl}rewards/get_user_rewards.php?user_id=$_userId');
      print("Fetching rewards from: $apiUrl");

      final response = await http.get(apiUrl).timeout(
          const Duration(seconds: 15));

      if (!mounted) return;

      if (response.statusCode == 200) {
        final responseBody = response.body;
        if (responseBody.trim().startsWith('<')) {
          print("HTML error from get_user_rewards: ${responseBody.substring(
              0, (responseBody.length > 200 ? 200 : responseBody.length))}");
          setState(() {
            _errorMessage = "Server error (HTML response). Please try again.";
            _isLoading = false;
          });
          return;
        }
        final data = json.decode(responseBody);
        if (data['success'] == true) {
          setState(() {
            _currentPoints = data['current_points'] ?? 0;
            _earnedBadges = (data['earned_badges'] as List)
                .map((b) => BadgeModel.fromJson(b))
                .toList();
            _allMilestoneBadges = (data['all_milestone_badges'] as List)
                .map((b) => BadgeModel.fromJson(b))
                .toList();
            _isLoading = false;
          });
        } else {
          setState(() {
            _errorMessage = data['message'] ?? "Failed to load rewards data.";
            _isLoading = false;
          });
        }
      } else {
        setState(() {
          _errorMessage =
          "Error: ${response.statusCode}. Failed to load rewards.";
          _isLoading = false;
        });
      }
    } catch (e) {
      print("Error fetching rewards: $e");
      if (mounted) {
        setState(() {
          _errorMessage = "An error occurred while fetching rewards: $e";
          _isLoading = false;
        });
      }
    }
  }


  @override
  Widget build(BuildContext context) {
    final Color themeColor = const Color(0xFF5A8F7B);
    final Color scaffoldBgColor = const Color(0xFFF0F4F3);

    return Scaffold(
      backgroundColor: scaffoldBgColor,
      appBar: AppBar(
        title: const Text('My Rewards'),
        backgroundColor: themeColor,
        foregroundColor: Colors.white,
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(
          valueColor: AlwaysStoppedAnimation<Color>(themeColor)))
          : _errorMessage != null
          ? Center(child: Padding(padding: const EdgeInsets.all(16.0),
          child: Text(_errorMessage!,
            style: const TextStyle(color: Colors.red, fontSize: 16),
            textAlign: TextAlign.center,)))
          : RefreshIndicator(
        onRefresh: _fetchRewardsData, // This calls the instance method
        color: themeColor,
        child: ListView(
          padding: const EdgeInsets.all(16.0),
          children: [
            _buildPointsCard(themeColor),
            const SizedBox(height: 24),
            _buildSectionTitle(
                "My Badges (${_earnedBadges.length})", themeColor),
            _earnedBadges.isEmpty
                ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 20.0),
              child: Center(child: Text(
                  "You haven't earned any badges yet. Keep saving!",
                  style: TextStyle(fontSize: 16, color: Colors.grey))),
            )
                : _buildBadgesGrid(_earnedBadges, earned: true),
            const SizedBox(height: 24),
            _buildSectionTitle("Milestone Badges Progress", themeColor),
            _buildMilestoneBadgesProgress(themeColor),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title, Color themeColor) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12.0),
      child: Text(
        title,
        style: TextStyle(fontSize: 20,
            fontWeight: FontWeight.bold,
            color: themeColor.withOpacity(0.9)),
      ),
    );
  }

  Widget _buildPointsCard(Color themeColor) {
    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Container(
        padding: const EdgeInsets.all(20.0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          gradient: LinearGradient(
            colors: [themeColor.withOpacity(0.85), themeColor],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Column(
          children: [
            const Text(
              "Your Current Points",
              style: TextStyle(fontSize: 18,
                  color: Colors.white70,
                  fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 8),
            Text(
              _currentPoints.toString(),
              style: const TextStyle(fontSize: 48,
                  fontWeight: FontWeight.bold,
                  color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBadgesGrid(List<BadgeModel> badges, {bool earned = false}) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 0.85,
      ),
      itemCount: badges.length,
      itemBuilder: (context, index) {
        final badge = badges[index];
        return _buildBadgeItem(badge, isEarned: earned);
      },
    );
  }

  Widget _buildBadgeItem(BadgeModel badge, {required bool isEarned}) {
    return Card(
      elevation: isEarned ? 3 : 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      color: isEarned ? Colors.white : Colors.grey.shade100,
      child: InkWell(
        onTap: () {
          showDialog(
            context: context,
            builder: (ctx) =>
                AlertDialog(
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15)),
                  title: Text(badge.name,
                      style: TextStyle(fontWeight: FontWeight.bold, color: Theme
                          .of(context)
                          .primaryColor)),
                  content: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Opacity(
                          opacity: isEarned ? 1.0 : 0.5,
                          child: Image.asset(
                            badge.iconAssetPath,
                            height: 70,
                            width: 70,
                            errorBuilder: (context, error, stackTrace) => Icon(
                                Icons.emoji_events, size: 70,
                                color: Colors.grey[400]),
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (badge.description != null &&
                            badge.description!.isNotEmpty)
                          Text(badge.description!, textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: 15, color: Colors.grey.shade700)),
                        const SizedBox(height: 10),
                        Text(
                            isEarned
                                ? "Points: ${badge.pointsRequired}"
                                : "Requires: ${badge.pointsRequired} Points",
                            style: TextStyle(color: Colors.grey[600],
                                fontWeight: FontWeight.w500)
                        ),
                        if (isEarned && badge.earnedAt != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4.0),
                            child: Text(
                                "Earned: ${MaterialLocalizations.of(context)
                                    .formatShortDate(badge.earnedAt!)}",
                                style: TextStyle(
                                    color: Colors.grey[500], fontSize: 12)),
                          ),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(child: Text("OK", style: TextStyle(color: Theme
                        .of(context)
                        .primaryColor)),
                        onPressed: () => Navigator.of(ctx).pop())
                  ],
                ),
          );
        },
        borderRadius: BorderRadius.circular(10.0),
        child: Padding(
          padding: const EdgeInsets.all(8.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Opacity(
                opacity: isEarned ? 1.0 : 0.4,
                child: Image.asset(
                    badge.iconAssetPath,
                    height: 50,
                    width: 50,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) {
                      print("Error loading badge image: ${badge
                          .iconAssetPath} - $error");
                      return Icon(Icons.broken_image_outlined, size: 50,
                          color: Colors.grey[300]);
                    }
                ),
              ),
              const SizedBox(height: 8),
              Text(
                badge.name,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: isEarned ? Colors.black87 : Colors.grey[600],
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // In rewards_page.dart

// ... other methods ...

  Widget _buildMilestoneBadgesProgress(Color themeColor) {
    if (_allMilestoneBadges.isEmpty) {
      return const Center(child: Text("No milestone badges configured yet."));
    }

    List<BadgeModel> badgesToShowProgressFor = _allMilestoneBadges;

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: badgesToShowProgressFor.length,
      separatorBuilder: (context, index) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final badge = badgesToShowProgressFor[index];
        final bool isEarned = _earnedBadges.any((eb) =>
        eb.badgeID == badge.badgeID);
        double progress = 0.0;

        if (badge.pointsRequired > 0) {
          progress = (_currentPoints / badge.pointsRequired).clamp(0.0, 1.0);
        } else if (badge.pointsRequired == 0 && _currentPoints >= 0) {
          progress = 1.0;
        }


        if (isEarned) progress = 1.0;

        return Card(
          elevation: 2,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10)),
          color: Colors.white,
          child: Padding(
            padding: const EdgeInsets.all(12.0),
            child: Row(
              children: [
                Opacity(
                  opacity: isEarned ? 1.0 : 0.6,
                  child: Image.asset(
                    badge.iconAssetPath, // This uses the getter from BadgeModel
                    height: 40,
                    width: 40,
                    // CORRECTED: Was 0, should match height or desired aspect
                    fit: BoxFit.contain,
                    // Added fit for better image scaling
                    errorBuilder: (c, e, s) => Icon(
                        Icons.emoji_events_outlined, size: 40,
                        color: Colors.grey[300]),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        badge.name,
                        style: TextStyle(fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: isEarned ? themeColor : Colors.black87),
                      ),
                      const SizedBox(height: 4),
                      if (!isEarned)
                        Text(
                          "${_currentPoints.clamp(0,
                              badge.pointsRequired)} / ${badge
                              .pointsRequired} Points",
                          style: TextStyle(fontSize: 12, color: Colors
                              .grey[600], fontWeight: FontWeight.w500),
                        ),
                      if(isEarned)
                        Text(
                          "Achieved!",
                          style: TextStyle(fontSize: 12,
                              color: themeColor,
                              fontWeight: FontWeight.bold),
                        ),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: progress,
                        backgroundColor: Colors.grey[200],
                        valueColor: AlwaysStoppedAnimation<Color>(
                            isEarned
                                ? themeColor.withOpacity(0.8)
                                : themeColor),
                        minHeight: 7,
                        borderRadius: BorderRadius.circular(3.5),
                      ),
                    ],
                  ),
                ),
                if (isEarned)
                  Padding(
                    padding: const EdgeInsets.only(left: 8.0),
                    child: Icon(Icons.check_circle_rounded, color: themeColor,
                        size: 24),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}