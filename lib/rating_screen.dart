// lib/rating_screen.dart
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
// import 'package:waste_less_chef/session_manager.dart'; // Not strictly needed if userId is passed

class RatingScreen extends StatefulWidget {
  final int matchId;
  final int riderId;
  final String riderName;
  final int userId;
  final String baseAppUrl; // Should be like http://ip/project_folder (no trailing slash)

  const RatingScreen({
    super.key,
    required this.matchId,
    required this.riderId,
    required this.riderName,
    required this.userId,
    required this.baseAppUrl,
  });

  @override
  State<RatingScreen> createState() => _RatingScreenState();
}

class _RatingScreenState extends State<RatingScreen> {
  int _selectedRating = 0;
  final TextEditingController _commentController = TextEditingController();
  bool _isSubmitting = false;

  void _submitRating() async {
    if (_selectedRating == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a star rating.')),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    // CORRECTED URL: Added slash before 'user'
    String apiUrl = '${widget.baseAppUrl}/user/submit_rating.php';
    print("Submitting rating to: $apiUrl");

    try {
      final response = await http.post(
        Uri.parse(apiUrl),
        body: {
          'user_id': widget.userId.toString(),
          'match_id': widget.matchId.toString(),
          'rider_id': widget.riderId.toString(),
          'rating_value': _selectedRating.toString(),
          'comment': _commentController.text.trim(),
        },
      ).timeout(const Duration(seconds: 20));

      if (!mounted) return;

      if (response.statusCode == 200) {
        final responseBody = response.body;
        if (responseBody.trim().startsWith('<')) {
          print("HTML error on submit_rating: $responseBody");
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Server error while submitting rating.')),
          );
          return;
        }
        final data = json.decode(responseBody);
        if (data['success'] == true) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Thank you for your rating!')),
          );
          Navigator.of(context).pop(true); // Pop with a result indicating success
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to submit rating: ${data['message'] ?? 'Unknown error'}')),
          );
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error submitting rating: Server responded with ${response.statusCode}. Body: ${response.body}')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('An error occurred: ${e.toString()}')),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Rate Delivery by ${widget.riderName}'),
        backgroundColor: Theme.of(context).primaryColor,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'How was your delivery experience for Match ID: M${widget.matchId} with Rider ${widget.riderName}?',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 20),
            Text('Your Rating:', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(5, (index) {
                return IconButton(
                  icon: Icon(
                    index < _selectedRating ? Icons.star : Icons.star_border,
                    color: Colors.amber,
                    size: 36,
                  ),
                  onPressed: _isSubmitting ? null : () {
                    setState(() {
                      _selectedRating = index + 1;
                    });
                  },
                );
              }),
            ),
            const SizedBox(height: 24),
            Text('Comments (Optional):', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            TextField(
              controller: _commentController,
              maxLines: 3,
              decoration: InputDecoration(
                hintText: 'Share your feedback...',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8.0),
                ),
              ),
              enabled: !_isSubmitting,
            ),
            const SizedBox(height: 30),
            Center(
              child: _isSubmitting
                  ? const CircularProgressIndicator()
                  : ElevatedButton.icon(
                icon: const Icon(Icons.send),
                label: const Text('Submit Rating'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Theme.of(context).primaryColor,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 15),
                  textStyle: const TextStyle(fontSize: 16),
                ),
                onPressed: _submitRating,
              ),
            ),
          ],
        ),
      ),
    );
  }
}