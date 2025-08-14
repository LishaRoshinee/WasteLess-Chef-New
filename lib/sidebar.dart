// lib/sidebar.dart
import 'package:flutter/material.dart';
import 'package:waste_less_chef/alert_restock_page.dart';
import 'package:waste_less_chef/user_donation_history_screen.dart';
import 'favorite_recipes_screen.dart';
import 'session_manager.dart';
import 'home.dart'; // Your actual home screen import
import 'expiry_alerts_page.dart';
import 'nearby_food_banks_page.dart';
import 'rewards_page.dart';
import 'waste_analytics_page.dart';
import 'login.dart'; // Your actual login page import

class Sidebar extends StatelessWidget {
  const Sidebar({super.key});

  @override
  Widget build(BuildContext context) {
    String? username = SessionManager.getUsername() ?? "User";
    String? role = SessionManager.role ?? "Unknown Role";
    String? profileImageUrl = SessionManager.getProfileImageUrl();

    print("Sidebar build: profileImageUrl = $profileImageUrl");

    Widget profileAvatar;
    if (profileImageUrl != null && profileImageUrl.isNotEmpty) {
      bool isValidUrl = Uri.tryParse(profileImageUrl)?.hasAbsolutePath ?? false;
      if (isValidUrl) {
        profileAvatar = CircleAvatar(
          radius: 40,
          backgroundColor: Colors.grey.shade300,
          backgroundImage: NetworkImage(profileImageUrl),
          onBackgroundImageError: (exception, stackTrace) {
            print("Error loading profile image in Sidebar: $exception for URL: $profileImageUrl");
          },
          child: const Text(''),
        );
      } else {
        print("Sidebar: Invalid profileImageUrl format: $profileImageUrl");
        profileAvatar = const Icon(
            Icons.account_circle,
            size: 80,
            color: Colors.white
        );
      }
    } else {
      profileAvatar = const Icon(
          Icons.account_circle,
          size: 80,
          color: Colors.white
      );
    }

    return Drawer(
      child: Container(
        color: Colors.white,
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            DrawerHeader(
              decoration: const BoxDecoration(color: Color(0xFF5A8F7B)),
              // *** ADJUSTED PADDING: Reduced bottom padding specifically ***
              padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 8.0), // Default bottom is 8.0, let's ensure it's not more.
              // You can try reducing top padding too if needed, e.g., 12.0 or 8.0
              margin: EdgeInsets.zero, // Ensure no external margin is affecting it.
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  profileAvatar,
                  // *** FURTHER REDUCED SIZEDBOX HEIGHT ***
                  const SizedBox(height: 6), // Reduced from 8 to 6 (or try 4, or even remove if text padding is enough)
                  Text(
                    username,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 19, // Slightly reduced username font size
                        fontWeight: FontWeight.bold),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                  Text(
                    "Role: $role",
                    style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13), // Slightly reduced role font size
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.dashboard, color: Colors.black),
              title: const Text('Dashboard'),
              onTap: () {
                Navigator.pop(context);
                Navigator.pushReplacement(
                  context,
                  MaterialPageRoute(builder: (context) => const HomeScreen()),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.warning, color: Colors.black),
              title: const Text('Expiry Alerts'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => ExpiryAlertsPage()),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.map, color: Colors.black),
              title: const Text('Nearby Food Banks'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (context) => NearbyFoodBanksPage()),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.star, color: Colors.black),
              title: const Text('Rewards'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => RewardsPage()),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.bar_chart, color: Colors.black),
              title: const Text('Waste Analytics'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (context) => WasteAnalyticsPage()),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.favorite, color: Colors.black),
              title: const Text('Favourites'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (context) => FavoriteRecipesScreen()),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.volunteer_activism, color: Colors.black),
              title: const Text('Donation history'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (context) => UserDonationHistoryScreen()),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.autorenew, color: Colors.black),
              title: const Text('Alert Restock'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (context) => AlertRestockPage()),
                );
              },
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.logout, color: Colors.red),
              title: const Text('Logout', style: TextStyle(color: Colors.red)),
              onTap: () {
                showDialog(
                  context: context,
                  builder: (BuildContext context) {
                    return AlertDialog(
                      title: const Text('Confirm Logout'),
                      content: const Text('Are you sure you want to log out?'),
                      actions: [
                        TextButton(
                          child: const Text('Cancel'),
                          onPressed: () {
                            Navigator.of(context).pop(); // Close the dialog
                          },
                        ),
                        TextButton(
                          child: const Text('Logout', style: TextStyle(color: Colors.red)),
                          onPressed: () {
                            Navigator.of(context).pop(); // Close the dialog
                            SessionManager.clearSession(); // Clear session
                            Navigator.of(context).pushAndRemoveUntil(
                              MaterialPageRoute(builder: (context) => const LoginPage()),
                                  (Route<dynamic> route) => false,
                            );
                          },
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}