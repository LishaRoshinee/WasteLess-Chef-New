// chat_screen.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io'; // For File
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

import 'chat_models.dart';

class ChatScreen extends StatefulWidget {
  final int matchId;
  final int currentUserId;
  final MessageSenderType currentUserType;
  final int otherPartyId;
  final MessageSenderType otherPartyType;
  final String chatTitle;
  final String baseAppUrl; // Should be like http://ip/project_folder (no trailing slash)

  const ChatScreen({
    super.key,
    required this.matchId,
    required this.currentUserId,
    required this.currentUserType,
    required this.otherPartyId,
    required this.otherPartyType,
    required this.chatTitle,
    required this.baseAppUrl,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  List<ChatMessage> _messages = [];
  bool _isLoading = true;
  Timer? _pollingTimer;
  bool _isSending = false;
  final ImagePicker _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _fetchAndFilterMessages();
    _startPolling();
  }

  @override
  void dispose() {
    _pollingTimer?.cancel();
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _startPolling() {
    _pollingTimer = Timer.periodic(const Duration(seconds: 5), (timer) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) { // Only poll if screen is active
        _fetchAndFilterMessages(isPolling: true);
      }
    });
  }


  Future<void> _fetchAndFilterMessages({bool isPolling = false}) async {
    if (!isPolling && mounted) setState(() => _isLoading = true);
    try {
      // Ensure widget.baseAppUrl does not have a trailing slash
      // and the path part starts with a slash if needed.
      final String apiUrl = '${widget.baseAppUrl}/chat/get_chat_messages.php';
      print("Fetching chat messages from: $apiUrl");

      final response = await http.post(
        Uri.parse(apiUrl),
        body: {
          'match_id': widget.matchId.toString(),
          'current_user_id': widget.currentUserId.toString(),
          'current_user_type': senderTypeToString(widget.currentUserType),
        },
      ).timeout(const Duration(seconds: 10));

      if (mounted) {
        if (response.statusCode == 200) {
          final responseBody = response.body;
          if (responseBody.trim().startsWith('<')) {
            print("HTML error on get_chat_messages: $responseBody");
            if (!isPolling) setState(() => _isLoading = false); return;
          }
          final data = json.decode(responseBody);
          if (data['success'] == true) {
            List<ChatMessage> allMessagesForMatch = (data['messages'] as List)
                .map((msgJson) => ChatMessage.fromJson(msgJson))
                .toList();

            List<ChatMessage> filteredMessages = allMessagesForMatch.where((msg) {
              bool isRelevantPair = (msg.senderId == widget.currentUserId && msg.senderType == widget.currentUserType &&
                  msg.receiverId == widget.otherPartyId && msg.receiverType == widget.otherPartyType) ||
                  (msg.senderId == widget.otherPartyId && msg.senderType == widget.otherPartyType &&
                      msg.receiverId == widget.currentUserId && msg.receiverType == widget.currentUserType);
              return isRelevantPair;
            }).toList();

            bool listChanged = filteredMessages.length != _messages.length;
            if (!listChanged && filteredMessages.isNotEmpty && _messages.isNotEmpty) {
              if (filteredMessages.last.messageId != _messages.last.messageId) listChanged = true;
            } else if ((filteredMessages.isEmpty && _messages.isNotEmpty) || (filteredMessages.isNotEmpty && _messages.isEmpty)) {
              listChanged = true;
            }

            if (listChanged || (!isPolling && _messages.isEmpty && filteredMessages.isNotEmpty) ) { // Ensure initial load populates if messages exist
              setState(() { _messages = filteredMessages;});
              _scrollToBottom();
            }
            if (!isPolling) setState(() => _isLoading = false); // Always set loading false after initial fetch attempt

          } else {
            print("Failed to fetch messages: ${data['message']}");
            if (!isPolling) setState(() => _isLoading = false);
          }
        } else {
          print("Error fetching messages: ${response.statusCode} - ${response.body}");
          if (!isPolling) setState(() => _isLoading = false);
        }
      }
    } catch (e) {
      print("Exception fetching messages: $e");
      if (mounted && !isPolling) setState(() => _isLoading = false);
    }
  }

  Future<void> _sendMessage({String? text, File? imageFile}) async {
    bool isImageMessage = imageFile != null;

    if (!isImageMessage && (text == null || text.trim().isEmpty)) return;
    if (isImageMessage && imageFile == null) { _showErrorSnackbar("Image file missing."); return; }
    if (_isSending) return;
    setState(() => _isSending = true);

    if (!isImageMessage) _messageController.clear();

    try {
      final String apiUrl = '${widget.baseAppUrl}/chat/send_chat_message.php';
      print("Sending chat message to: $apiUrl");
      var request = http.MultipartRequest('POST', Uri.parse(apiUrl));

      request.fields['match_id'] = widget.matchId.toString();
      request.fields['sender_id'] = widget.currentUserId.toString();
      request.fields['sender_type'] = senderTypeToString(widget.currentUserType);
      request.fields['receiver_id'] = widget.otherPartyId.toString();
      request.fields['receiver_type'] = senderTypeToString(widget.otherPartyType);

      if (text != null && text.isNotEmpty) request.fields['message_text'] = text;
      else if (isImageMessage) request.fields['message_text'] = "";

      if (imageFile != null) {
        request.files.add(await http.MultipartFile.fromPath(
            'image_file',
            imageFile.path,
            filename: p.basename(imageFile.path)
        ));
        // The PHP script now handles these flags internally based on sender/receiver types for proofs
        // if (widget.currentUserType == MessageSenderType.rider) {
        //   if (widget.otherPartyType == MessageSenderType.user) request.fields['is_proof_of_pickup'] = '1';
        //   else if (widget.otherPartyType == MessageSenderType.foodbank) request.fields['is_proof_of_delivery'] = '1';
        // }
      }
      final streamedResponse = await request.send().timeout(const Duration(seconds: 30));
      final response = await http.Response.fromStream(streamedResponse);
      if (mounted) {
        if (response.statusCode == 200) {
          final responseBody = response.body;
          if (responseBody.trim().startsWith('<')) {
            _showErrorSnackbar('Server error: Received HTML instead of JSON. Check PHP script.');
            print("HTML error on send_chat_message: $responseBody");
            return;
          }
          final data = json.decode(responseBody);
          if (data['success'] == true) {
            _fetchAndFilterMessages(); // Refresh messages
          } else { _showErrorSnackbar(data['message'] ?? 'Failed to send.');}
        } else { _showErrorSnackbar('Error sending: ${response.statusCode} - ${response.body}');}
      }
    } catch (e) { if (mounted) _showErrorSnackbar('An error occurred: ${e.toString()}');
    } finally { if (mounted) setState(() => _isSending = false); }
  }


  Future<void> _pickImage(ImageSource source) async {
    try {
      final XFile? pickedFile = await _picker.pickImage(
        source: source, imageQuality: 70, maxWidth: 1024, maxHeight: 1024,
      );

      if (pickedFile != null) {
        File imageFile = File(pickedFile.path);
        String dialogTitle = "Send Image?";
        String sendButtonText = "Send";
        String accompanyingText = ""; // General images might not need predefined text

        // Rider specific logic for proof text
        bool isProof = false;
        if (widget.currentUserType == MessageSenderType.rider) {
          if (widget.otherPartyType == MessageSenderType.user) {
            accompanyingText = "Proof of Pickup";
            isProof = true;
          } else if (widget.otherPartyType == MessageSenderType.foodbank) {
            accompanyingText = "Proof of Delivery";
            isProof = true;
          }
          if(isProof){
            dialogTitle = "Send Image as Proof?";
            sendButtonText = "Send Proof";
          }
        }

        bool? confirmSend = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(dialogTitle),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              Image.file(imageFile, height: 150, fit: BoxFit.cover),
              const SizedBox(height: 10),
              if (isProof && accompanyingText.isNotEmpty) Text(accompanyingText, style: const TextStyle(fontStyle: FontStyle.italic)),
            ]),
            actions: [
              TextButton(child: const Text('Cancel'), onPressed: () => Navigator.of(ctx).pop(false)),
              TextButton(child: Text(sendButtonText), onPressed: () => Navigator.of(ctx).pop(true)),
            ],
          ),
        );

        if (confirmSend == true) {
          _sendMessage(imageFile: imageFile, text: accompanyingText);
        }
      }
    } catch (e) { _showErrorSnackbar('Error picking image: $e'); }
  }

  void _showImageSourceActionSheet(BuildContext context) {
    showModalBottomSheet(
        context: context,
        builder: (BuildContext bc) {
          return SafeArea( child: Wrap( children: <Widget>[
            ListTile( leading: const Icon(Icons.photo_library), title: const Text('Photo Library'),
                onTap: () { _pickImage(ImageSource.gallery); Navigator.of(context).pop(); }),
            ListTile( leading: const Icon(Icons.photo_camera), title: const Text('Camera'),
              onTap: () { _pickImage(ImageSource.camera); Navigator.of(context).pop(); }, ),
          ],),);
        });
  }
  void _scrollToBottom() {
    if (_scrollController.hasClients && _messages.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) _scrollController.animateTo( _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      }); }}
  void _showErrorSnackbar(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), backgroundColor: Colors.red));
  }


  @override
  Widget build(BuildContext context) {
    bool showCameraIcon = true;

    return Scaffold(
      appBar: AppBar( title: Text(widget.chatTitle), backgroundColor: Theme.of(context).primaryColor, foregroundColor: Colors.white,),
      body: Column(
        children: [
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _messages.isEmpty
                ? Center(child: Text('No messages with ${widget.chatTitle.replaceFirst("Chat with ","")}. Say hi!'))
                : ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.all(8.0),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final message = _messages[index];
                final bool isMe = message.senderId == widget.currentUserId &&
                    message.senderType == widget.currentUserType;
                return _buildMessageBubble(message, isMe);
              },
            ),
          ),
          _buildMessageInputField(showCameraIcon: showCameraIcon),
        ],
      ),
    );
  }

  Widget _buildMessageBubble(ChatMessage message, bool isMe) {
    String? displayImageUrl = (message.imageUrl != null && message.imageUrl!.isNotEmpty)
        ? _getFullImageUrl(message.imageUrl!)
        : null;

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4.0, horizontal: 8.0),
        padding: const EdgeInsets.symmetric(vertical: 10.0, horizontal: 14.0),
        decoration: BoxDecoration(
          color: isMe ? Theme.of(context).primaryColor.withOpacity(0.9) : Colors.grey[300],
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(12.0), topRight: const Radius.circular(12.0),
            bottomLeft: isMe ? const Radius.circular(12.0) : Radius.zero,
            bottomRight: isMe ? Radius.zero : const Radius.circular(12.0),
          ),),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
        child: Column(
          crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (displayImageUrl != null)
              GestureDetector(
                onTap: () => showDialog(context: context, builder: (_) => Dialog(child: Image.network(displayImageUrl!))),
                child: Padding(
                  padding: EdgeInsets.only(bottom: (message.messageText != null && message.messageText!.isNotEmpty) ? 5.0 : 0.0),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: 200, maxWidth: MediaQuery.of(context).size.width * 0.7),
                    child: Image.network(
                      displayImageUrl,
                      fit: BoxFit.contain,
                      loadingBuilder: (ctx, child, progress) => progress == null ? child : Center(child: CircularProgressIndicator(value: progress.expectedTotalBytes != null ? progress.cumulativeBytesLoaded / progress.expectedTotalBytes! : null)),
                      errorBuilder: (ctx, error, stack) => Icon(Icons.broken_image, color: isMe ? Colors.white70 : Colors.black54, size: 50),
                    ),
                  ),
                ),
              ),
            if (message.messageText != null && message.messageText!.isNotEmpty)
              Text(
                message.messageText!,
                style: TextStyle(color: isMe ? Colors.white : Colors.black87, fontSize: 15),
              ),
            const SizedBox(height: 4.0),
            Text(
              DateFormat('hh:mm a').format(message.timestamp.toLocal()),
              style: TextStyle(color: isMe ? Colors.white70 : Colors.black54, fontSize: 10.0),
            ),
          ],
        ),
      ),
    );
  }

  String? _getFullImageUrl(String relativePathFromDB) {
    if (widget.baseAppUrl.isNotEmpty && relativePathFromDB.isNotEmpty) {
      String baseUrl = widget.baseAppUrl; // e.g., http://ip/waste_less_chef (no trailing slash)
      String path = relativePathFromDB; // e.g., uploads/chat_images/img.jpg

      // Ensure no double slashes if relativePath already starts with one (it shouldn't if stored correctly)
      if (path.startsWith('/')) {
        path = path.substring(1);
      }
      return "$baseUrl/$path";
    }
    return null;
  }

  Widget _buildMessageInputField({required bool showCameraIcon}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 8.0),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        boxShadow: [ BoxShadow( offset: const Offset(0, -1), blurRadius: 3.0, color: Colors.grey.withOpacity(0.1), ),],
      ),
      child: Row(
        children: [
          if (showCameraIcon) IconButton( icon: Icon(Icons.camera_alt_outlined, color: Theme.of(context).primaryColor),
            onPressed: _isSending ? null : () => _showImageSourceActionSheet(context), ),
          if (!showCameraIcon) const SizedBox(width: 8),
          Expanded( child: TextField( controller: _messageController, textCapitalization: TextCapitalization.sentences,
            minLines: 1, maxLines: 5,
            decoration: InputDecoration( hintText: 'Type a message...', border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(25.0), borderSide: BorderSide.none,),
              filled: true, fillColor: Colors.grey[100],
              contentPadding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 10.0), ),
            onSubmitted: _isSending ? null : (value) { if (value.trim().isNotEmpty) _sendMessage(text: value.trim()); },
          ),),
          const SizedBox(width: 8.0),
          IconButton( icon: _isSending ? SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2, color: Theme.of(context).primaryColor))
              : Icon(Icons.send, color: Theme.of(context).primaryColor),
              onPressed: _isSending ? null : () { if (_messageController.text.trim().isNotEmpty) {
                _sendMessage(text: _messageController.text.trim()); }} ),
        ],
      ),
    );
  }
}