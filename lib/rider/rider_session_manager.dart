// rider_session_manager.dart (Simplified Example)
import 'package:shared_preferences/shared_preferences.dart';

class RiderSessionManager {
  static const String _isLoggedInKey = 'rider_isLoggedIn';
  static const String _riderIdKey = 'rider_riderId';
  static const String _usernameKey = 'rider_username';
  static const String _emailKey = 'rider_email';
  static const String _locationKey = 'rider_location'; // Rider's city/general location
  static const String _authTokenKey = 'rider_authToken';


  static Future<void> createSession(
      int riderId, String username, String email, String location, String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_isLoggedInKey, true);
    await prefs.setInt(_riderIdKey, riderId);
    await prefs.setString(_usernameKey, username);
    await prefs.setString(_emailKey, email);
    await prefs.setString(_locationKey, location);
    await prefs.setString(_authTokenKey, token);
  }

  static Future<void> clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_isLoggedInKey);
    await prefs.remove(_riderIdKey);
    await prefs.remove(_usernameKey);
    await prefs.remove(_emailKey);
    await prefs.remove(_locationKey);
    await prefs.remove(_authTokenKey);

  }

  static bool isLoggedInSync() {
    // This is a synchronous way if SharedPreferences is already initialized
    // Be cautious using this, prefer async for reliability
    // For actual usage, you'd likely load this in an init state or use a state management solution
    return _prefs?.getBool(_isLoggedInKey) ?? false;
  }


  static SharedPreferences? _prefs;

  static Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
  }


  static Future<bool> isLoggedIn() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_isLoggedInKey) ?? false;
  }

  static Future<int?> getRiderId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_riderIdKey);
  }

  static Future<String?> getUsername() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_usernameKey);
  }

  static Future<String?> getEmail() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_emailKey);
  }

  static Future<String?> getRiderLocation() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_locationKey);
  }
  static Future<String?> getAuthToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_authTokenKey);
  }

  // Synchronous getters (use with caution, ensure init() has been called)
  static int? getRiderIdSync() => _prefs?.getInt(_riderIdKey);
  static String? getUsernameSync() => _prefs?.getString(_usernameKey);
  static String? getEmailSync() => _prefs?.getString(_emailKey);
  static String? getRiderLocationSync() => _prefs?.getString(_locationKey);
  static String? getAuthTokenSync() => _prefs?.getString(_authTokenKey);

}