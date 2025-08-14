class SessionManager {
  static String? authToken;
  static String? username;
  static String? userid;
  static String? role;
  static String? email;
  static String? profileImageUrl; // Added for profile image

  static bool isLoggedIn() {
    return authToken != null;
  }

  static void startSession(String token, String uid, String user, String userRole, String userEmail, String? userProfileImageUrl) {
    authToken = token;
    username = user;
    userid = uid;
    role = userRole;
    email = userEmail;
    profileImageUrl = userProfileImageUrl; // Store profile image URL
  }

  static void clearSession() {
    authToken = null;
    username = null;
    userid = null;
    role = null;
    email = null;
    profileImageUrl = null; // Clear profile image URL
  }
  static String? getUsername() {
    return username;
  }

  static String? getUserId(){
    return userid;
  }
  static String? getEmail() { // Add email getter
    return email;
  }

  static String? getProfileImageUrl() { // Getter for profile image URL
    return profileImageUrl;
  }
}

