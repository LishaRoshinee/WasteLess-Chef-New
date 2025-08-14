// lib/chat_list_item_model.dart
// ... (ensure MessageSenderType and senderTypeFromString are imported from chat_models.dart)

import 'chat_models.dart';

class ChatListItemModel { // Assuming this is your ChatListItemModel
  final int matchId;
  final int otherPartyId;
  final String otherPartyName;
  final String? otherPartyProfileImageUrl; // <<<< ADDED/ENSURE
  final String lastMessageDisplay;
  final DateTime? lastMessageTimestamp;
  final int unreadCount;
  final MessageSenderType otherPartyType;
  final String donationContext; // <<< ADDED as per your get_chat_list.php

  ChatListItemModel({
    required this.matchId,
    required this.otherPartyId,
    required this.otherPartyName,
    this.otherPartyProfileImageUrl, // <<<< ADDED/ENSURE
    required this.lastMessageDisplay,
    this.lastMessageTimestamp,
    required this.unreadCount,
    required this.otherPartyType,
    required this.donationContext, // <<< ADDED
  });

  factory ChatListItemModel.fromJson(Map<String, dynamic> json, String baseAppUrl) {
    String? lastMsgText = json['LastMessageText']?.toString();
    String? lastMsgImgUrl = json['LastMessageImageURL']?.toString();
    String displayLastMessage = "No messages yet";

    if (lastMsgText != null && lastMsgText.isNotEmpty) {
      displayLastMessage = lastMsgText;
    } else if (lastMsgImgUrl != null && lastMsgImgUrl.isNotEmpty) {
      displayLastMessage = '[Image]'; // Indicate an image was the last message
    } else if (json['LastMessageTimestamp'] != null) {
      displayLastMessage = 'Chat started'; // If timestamp but no text/image
    }

    String? profileImgPath = json['OtherPartyProfileImage']?.toString();
    String? fullProfileImageUrl;
    if (profileImgPath != null && profileImgPath.isNotEmpty) {
      if (!profileImgPath.toLowerCase().startsWith('http')) {
        String tempBaseUrl = baseAppUrl;
        if (!tempBaseUrl.endsWith('/')) tempBaseUrl += '/';
        fullProfileImageUrl = tempBaseUrl + (profileImgPath.startsWith('/') ? profileImgPath.substring(1) : profileImgPath);
      } else {
        fullProfileImageUrl = profileImgPath;
      }
    }

    return ChatListItemModel(
      matchId: int.tryParse(json['MatchID'].toString()) ?? 0,
      otherPartyId: int.tryParse(json['OtherPartyID'].toString()) ?? 0,
      otherPartyName: json['OtherPartyName'] ?? 'Chat Partner',
      otherPartyProfileImageUrl: fullProfileImageUrl, // <<<< ADDED/ENSURE
      lastMessageDisplay: displayLastMessage,
      lastMessageTimestamp: json['LastMessageTimestamp'] != null
          ? (DateTime.tryParse(json['LastMessageTimestamp'].toString())?.toLocal())
          : null,
      unreadCount: int.tryParse(json['UnreadCount'].toString()) ?? 0,
      otherPartyType: senderTypeFromString(json['OtherPartyType']?.toString()),
      donationContext: json['DonationContext']?.toString() ?? 'Delivery Context N/A', // <<<< ADDED
    );
  }
}