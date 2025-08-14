// lib/foodbank/foodbank_bottom_navigation_bar.dart
import 'package:flutter/material.dart';

class FoodbankBottomNavigationBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;

  const FoodbankBottomNavigationBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  // Define theme colors
  // Using the same primaryColor as FoodbankHomeScreen's AppBar
  static const Color navigationBarBackgroundColor = Color(0xFF5A8F7B);
  static const Color unselectedItemColor = Colors.white70; // Lighter white for unselected items on dark background
  static const Color selectedItemColor = Colors.white;     // Pure white for selected items

  @override
  Widget build(BuildContext context) {
    return BottomNavigationBar(
      currentIndex: currentIndex,
      onTap: onTap,
      type: BottomNavigationBarType.fixed,
      backgroundColor: navigationBarBackgroundColor,
      selectedItemColor: selectedItemColor,
      unselectedItemColor: unselectedItemColor,
      selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
      unselectedLabelStyle: const TextStyle(fontSize: 12.0),
      elevation: 8.0,
      items: const [
        BottomNavigationBarItem(
          icon: Icon(Icons.dashboard_outlined),
          activeIcon: Icon(Icons.dashboard_rounded),
          label: 'Dashboard',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.local_mall_outlined),
          activeIcon: Icon(Icons.local_mall_rounded),
          label: 'Donations',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.history_outlined),
          activeIcon: Icon(Icons.history_rounded),
          label: 'History',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.account_balance_wallet_outlined),
          activeIcon: Icon(Icons.account_balance_wallet),
          label: 'Wallet',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.pending_actions_outlined), // UPDATED ICON
          activeIcon: Icon(Icons.pending_actions_rounded), // UPDATED ACTIVE ICON
          label: 'Requests', // UPDATED LABEL
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.person_outline),
          activeIcon: Icon(Icons.person_rounded),
          label: 'Profile',
        ),
      ],
    );
  }
}