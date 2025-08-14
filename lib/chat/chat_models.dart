// lib/chat/chat_models.dart
import 'package:flutter/material.dart';

enum MessageSenderType { user, rider, foodbank, system }

// lib/chat/chat_models.dart

// Helper function to convert MessageSenderType to string (CAPITALIZED)
String senderTypeToString(MessageSenderType type) {
  String s = type.toString().split('.').last;
  if (s.isEmpty) return '';
  // Capitalize the first letter
  return s[0].toUpperCase() + s.substring(1); // e.g., "user" becomes "User"
}

// senderTypeFromString can remain as is, as it uses .toLowerCase() making it flexible for input
MessageSenderType senderTypeFromString(String? type) {
  switch (type?.toLowerCase()) {
    case 'user':
      return MessageSenderType.user;
    case 'rider':
      return MessageSenderType.rider;
    case 'foodbank':
      return MessageSenderType.foodbank;
    case 'system':
      return MessageSenderType.system;
    default:
      print('Warning: Unknown sender type string: $type. Defaulting to system.');
      return MessageSenderType.system;
  }
}

// ... rest of the ChatMessage and ChatListItem models

// lib/chat/chat_models.dart

// ... (MessageSenderType and helpers remain the same) ...

// lib/chat/chat_models.dart

// ... (MessageSenderType and helpers remain the same) ...

// lib/chat/chat_models.dart

// ... (MessageSenderType and helpers remain the same) ...

class ChatMessage {
  final int messageId;
  final int matchId;
  final int senderId;
  final MessageSenderType senderType;
  final int receiverId;
  final MessageSenderType receiverType;
  final String? messageText;
  final String? imageUrl; // ADDED BACK
  final DateTime timestamp;
  final bool isRead;

  ChatMessage({
    required this.messageId,
    required this.matchId,
    required this.senderId,
    required this.senderType,
    required this.receiverId,
    required this.receiverType,
    this.messageText,
    this.imageUrl, // ADDED BACK
    required this.timestamp,
    required this.isRead,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    return ChatMessage(
      messageId: int.parse(json['MessageID'].toString()),
      matchId: int.parse(json['MatchID'].toString()),
      senderId: int.parse(json['SenderID'].toString()),
      senderType: senderTypeFromString(json['SenderType']),
      receiverId: int.parse(json['ReceiverID'].toString()),
      receiverType: senderTypeFromString(json['ReceiverType']),
      messageText: json['MessageText'],
      imageUrl: json['ImageURL'], // ADDED BACK - PHP will send null if not set
      timestamp: DateTime.parse(json['Timestamp']),
      isRead: json['IsRead'] == true || json['IsRead'] == 1 || json['IsRead'] == '1',
    );
  }
}

// ... (ChatListItem remains the same) ...

// ... (ChatListItem remains the same) ...

// ... (ChatListItem remains the same) ...

class ChatListItem {
  final int matchId;
  final int otherPartyId; // Rider's ID
  final MessageSenderType otherPartyType; // Should be Rider
  final String otherPartyName; // Rider's Name
  final String? lastMessageText;
  final DateTime? lastMessageTimestamp;
  final int unreadCount;
  final String donationContext; // e.g., "Delivery for D123 (Pickup: Location A)"

  ChatListItem({
    required this.matchId,
    required this.otherPartyId,
    required this.otherPartyType,
    required this.otherPartyName,
    this.lastMessageText,
    this.lastMessageTimestamp,
    required this.unreadCount,
    required this.donationContext,
  });

  factory ChatListItem.fromJson(Map<String, dynamic> json) {
    return ChatListItem(
      matchId: int.parse(json['MatchID'].toString()),
      otherPartyId: int.parse(json['OtherPartyID'].toString()),
      otherPartyType: senderTypeFromString(json['OtherPartyType']),
      otherPartyName: json['OtherPartyName'] ?? 'Unknown Rider',
      lastMessageText: json['LastMessageText'],
      lastMessageTimestamp: json['LastMessageTimestamp'] != null
          ? DateTime.parse(json['LastMessageTimestamp'])
          : null,
      unreadCount: int.parse(json['UnreadCount'].toString()),
      donationContext: json['DonationContext'] ?? 'Delivery Context N/A',
    );
  }
}