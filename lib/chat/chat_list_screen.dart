// lib/chat/chat_list_screen.dart
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'chat_models.dart';
import 'chat_screen.dart';

class ChatListScreen extends StatefulWidget {
  final int currentUserId;
  final MessageSenderType currentUserType;
  final String baseAppUrl; // e.g., http://<ip>/waste_less_chef/

  const ChatListScreen({
    super.key,
    required this.currentUserId,
    required this.currentUserType,
    required this.baseAppUrl,
  });

  @override
  State<ChatListScreen> createState() => _ChatListScreenState();
}

class _ChatListScreenState extends State<ChatListScreen> {
  List<ChatListItem> _chatList = [];
  bool _isLoading = true;
  String _errorMessage = '';
  Timer? _pollingTimer;

  @override
  void initState() {
    super.initState();
    _fetchChatList();
    _startPolling();
  }

  @override
  void dispose() {
    _pollingTimer?.cancel();
    super.dispose();
  }

  void _startPolling() {
    _pollingTimer = Timer.periodic(const Duration(seconds: 15), (timer) {
      if (mounted) {
        _fetchChatList(isPolling: true);
      }
    });
  }

  Future<void> _fetchChatList({bool isPolling = false}) async {
    if (!isPolling && mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = '';
      });
    }

    try {
      final response = await http.post(
        Uri.parse('${widget.baseAppUrl}chat/get_chat_list.php'),
        body: {
          'current_user_id': widget.currentUserId.toString(),
          'current_user_type': senderTypeToString(widget.currentUserType),
        },
      ).timeout(const Duration(seconds: 15));

      if (mounted) {
        if (response.statusCode == 200) {
          final responseBody = response.body;
          if (responseBody.trim().startsWith('<')) { // Check for HTML error
            print("Server returned HTML error on chat list: $responseBody");
            if (!isPolling) {
              setState(() {
                _isLoading = false;
                _errorMessage = 'Server error. Please try again later.';
              });
            }
            return;
          }
          final data = json.decode(responseBody);
          if (data['success'] == true) {
            List<ChatListItem> newChatList = (data['chat_list'] as List)
                .map((itemJson) => ChatListItem.fromJson(itemJson))
                .toList();

            // Basic check to avoid unnecessary rebuilds if list hasn't changed significantly
            bool listChanged = newChatList.length != _chatList.length;
            if (!listChanged && newChatList.isNotEmpty && _chatList.isNotEmpty) {
              // More specific check, e.g., by last message timestamp or unread count
              for (int i = 0; i < newChatList.length; i++) {
                if (newChatList[i].matchId == _chatList[i].matchId &&
                    (newChatList[i].lastMessageTimestamp != _chatList[i].lastMessageTimestamp ||
                        newChatList[i].unreadCount != _chatList[i].unreadCount)) {
                  listChanged = true;
                  break;
                } else if (newChatList[i].matchId != _chatList[i].matchId) {
                  // If order or items changed
                  listChanged = true;
                  break;
                }
              }
            }


            if (listChanged || _chatList.isEmpty && newChatList.isNotEmpty || isPolling && newChatList.isNotEmpty) {
              setState(() {
                _chatList = newChatList;
                _isLoading = false;
              });
            } else if (!isPolling) {
              setState(() => _isLoading = false);
            }

          } else {
            setState(() {
              _errorMessage = data['message'] ?? 'Failed to load chat list.';
              _isLoading = false;
            });
          }
        } else {
          setState(() {
            _errorMessage = 'Error: ${response.statusCode}';
            _isLoading = false;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'An error occurred: ${e.toString()}';
          _isLoading = false;
        });
      }
    }
  }

  void _navigateToChat(ChatListItem chatItem) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ChatScreen(
          matchId: chatItem.matchId,
          currentUserId: widget.currentUserId,
          currentUserType: widget.currentUserType,
          otherPartyId: chatItem.otherPartyId,
          otherPartyType: chatItem.otherPartyType, // This should be Rider
          chatTitle: 'Chat with ${chatItem.otherPartyName}',
          baseAppUrl: widget.baseAppUrl,
        ),
      ),
    ).then((_) => _fetchChatList()); // Refresh list when returning from chat
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Chats'),
        backgroundColor: Theme.of(context).primaryColor,
        foregroundColor: Colors.white,
      ),
      body: RefreshIndicator(
        onRefresh: _fetchChatList,
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _errorMessage.isNotEmpty
            ? Center(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(_errorMessage, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
                  const SizedBox(height: 10),
                  ElevatedButton(onPressed: _fetchChatList, child: const Text('Retry'))
                ],
              ),
            ))
            : _chatList.isEmpty
            ? Center(
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Text(
              'No active chats found.',
              style: TextStyle(fontSize: 16, color: Colors.grey[600]),
              textAlign: TextAlign.center,
            ),
          ),
        )
            : ListView.separated(
          itemCount: _chatList.length,
          separatorBuilder: (context, index) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final chatItem = _chatList[index];
            return ListTile(
              leading: CircleAvatar(
                backgroundColor: Theme.of(context).primaryColor.withAlpha(50),
                child: Icon(Icons.person, color: Theme.of(context).primaryColor),
                // You could try to fetch Rider's profile image if available
              ),
              title: Text(
                chatItem.otherPartyName,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    chatItem.donationContext,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                  ),
                  if (chatItem.lastMessageText != null)
                    Text(
                      chatItem.lastMessageText!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: chatItem.unreadCount > 0 ? FontWeight.bold : FontWeight.normal,
                        color: chatItem.unreadCount > 0 ? Theme.of(context).primaryColorDark : Colors.grey[600],
                      ),
                    ),
                ],
              ),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (chatItem.lastMessageTimestamp != null)
                    Text(
                      DateFormat('hh:mm a').format(chatItem.lastMessageTimestamp!.toLocal()),
                      style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                    ),
                  if (chatItem.unreadCount > 0) ...[
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.red,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        chatItem.unreadCount.toString(),
                        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ],
              ),
              onTap: () => _navigateToChat(chatItem),
            );
          },
        ),
      ),
    );
  }
}