// lib/foodbank_session_manager.dart
import 'package:shared_preferences/shared_preferences.dart';

class FoodbankSessionManager {
  static const String _isLoggedInKey = 'foodbank_isLoggedIn';
  static const String _foodbankIdKey = 'foodbank_foodbankId';
  static const String _nameKey = 'foodbank_name'; // Using 'name' instead of 'username'
  static const String _emailKey = 'foodbank_email';
  static const String _locationKey = 'foodbank_location';
  static const String _authTokenKey = 'foodbank_authToken';
  static const String _roleKey = 'foodbank_role'; // To explicitly store "Foodbank"

  static SharedPreferences? _prefs;

  static Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
  }

  static Future<void> createSession({
    required int foodbankId,
    required String name,
    required String email,
    String? location, // Location can be optional for foodbanks initially
    required String token,
  }) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    await prefs.setBool(_isLoggedInKey, true);
    await prefs.setInt(_foodbankIdKey, foodbankId);
    await prefs.setString(_nameKey, name);
    await prefs.setString(_emailKey, email);
    if (location != null) {
      await prefs.setString(_locationKey, location);
    } else {
      await prefs.remove(_locationKey); // Ensure it's cleared if null
    }
    await prefs.setString(_authTokenKey, token);
    await prefs.setString(_roleKey, 'Foodbank'); // Store the role
  }

  static Future<void> clearSession() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    await prefs.remove(_isLoggedInKey);
    await prefs.remove(_foodbankIdKey);
    await prefs.remove(_nameKey);
    await prefs.remove(_emailKey);
    await prefs.remove(_locationKey);
    await prefs.remove(_authTokenKey);
    await prefs.remove(_roleKey);
  }

  static Future<bool> isLoggedIn() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    return prefs.getBool(_isLoggedInKey) ?? false;
  }

  // Getter for Foodbank ID (specific to Foodbank)
  static Future<int?> getFoodbankId() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    return prefs.getInt(_foodbankIdKey);
  }

  // Common getters that might be useful (similar to User/Rider)
  static Future<String?> getName() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    return prefs.getString(_nameKey);
  }

  static Future<String?> getEmail() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    return prefs.getString(_emailKey);
  }

  static Future<String?> getLocation() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    return prefs.getString(_locationKey);
  }

  static Future<String?> getAuthToken() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    return prefs.getString(_authTokenKey);
  }
  static Future<String?> getRole() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    return prefs.getString(_roleKey);
  }


  // Synchronous getters (use with caution, ensure init() has been called)
  static bool isLoggedInSync() => _prefs?.getBool(_isLoggedInKey) ?? false;
  static int? getFoodbankIdSync() => _prefs?.getInt(_foodbankIdKey);
  static String? getNameSync() => _prefs?.getString(_nameKey);
  static String? getEmailSync() => _prefs?.getString(_emailKey);
  static String? getLocationSync() => _prefs?.getString(_locationKey);
  static String? getAuthTokenSync() => _prefs?.getString(_authTokenKey);
  static String? getRoleSync() => _prefs?.getString(_roleKey);
}