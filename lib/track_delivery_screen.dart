// track_delivery_screen.dart
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geocoding/geocoding.dart' as geocoding;
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:waste_less_chef/session_manager.dart'; // User session
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_polyline_points/flutter_polyline_points.dart';

import 'package:waste_less_chef/chat/chat_screen.dart';
import 'package:waste_less_chef/chat/chat_models.dart';
import 'package:waste_less_chef/rewards_page.dart'; // Added import for RewardsPage

class TrackDeliveryScreen extends StatefulWidget {
  final Map<String, dynamic> initialDeliveryDetails;
  final String baseAppUrl;

  const TrackDeliveryScreen({
    super.key,
    required Map<String, dynamic> deliveryDetails,
    required this.baseAppUrl,
  }) : initialDeliveryDetails = deliveryDetails;

  @override
  State<TrackDeliveryScreen> createState() => _TrackDeliveryScreenState();
}

class _TrackDeliveryScreenState extends State<TrackDeliveryScreen> {
  GoogleMapController? _mapController;
  Set<Marker> _markers = {};
  Set<Polyline> _polylines = {};
  LatLng? _pickupLatLng;
  LatLng? _dropOffLatLng;

  late Map<String, dynamic> _currentDeliveryDetails;
  String _currentMatchStatus = 'Unknown'; // General display status
  bool _isLoadingMap = true;
  bool _isFetchingDetails = false;
  String _mapErrorMessage = '';
  String _googleApiKey = '';

  int? _currentUserId;
  int _unreadFromRider = 0;
  Timer? _unreadChatPollingTimer;
  Timer? _deliveryStatusPollingTimer;

  // To track previous status for awarding points only once for this delivery
  String _previousMatchStatusForPointsAward = '';

  @override
  void initState() {
    super.initState();
    _currentDeliveryDetails = Map<String, dynamic>.from(widget.initialDeliveryDetails);
    _currentMatchStatus = _currentDeliveryDetails['MatchStatus']?.toString() ?? 'Fetching...';
    _previousMatchStatusForPointsAward = _currentMatchStatus; // Initialize with current status
    _initializeScreen();
  }

  Future<void> _initializeScreen() async {
    _currentUserId = int.tryParse(SessionManager.getUserId() ?? "");
    await _loadEnv();
    await _geocodeAddressesAndSetupMap();

    if (mounted && _currentUserId != null && _currentDeliveryDetails['RiderID'] != null) {
      await _fetchSpecificUnreadCounts();
      _startUnreadChatPolling();
    }
    _startDeliveryStatusPolling();

    if (mounted) {
      setState(() {
        _isLoadingMap = false;
      });
    }
  }

  @override
  void dispose() {
    _unreadChatPollingTimer?.cancel();
    _deliveryStatusPollingTimer?.cancel();
    _mapController?.dispose();
    super.dispose();
  }

  void _startUnreadChatPolling() {
    _unreadChatPollingTimer?.cancel();
    _unreadChatPollingTimer = Timer.periodic(const Duration(seconds: 10), (timer) {
      if (mounted && _currentUserId != null && ModalRoute.of(context)?.isCurrent == true) {
        _fetchSpecificUnreadCounts();
      }
    });
  }

  void _startDeliveryStatusPolling() {
    _deliveryStatusPollingTimer?.cancel();
    _deliveryStatusPollingTimer = Timer.periodic(const Duration(seconds: 20), (timer) {
      if (mounted && _currentUserId != null && ModalRoute.of(context)?.isCurrent == true) {
        _refreshDeliveryDetails();
      }
    });
  }

  // Helper method for awarding donation points
  void _awardDonationPoints(dynamic donationIdDynamic) {
    if (_currentUserId != null && context.mounted) { // Ensure context is available
      int? donationId = donationIdDynamic is int
          ? donationIdDynamic
          : int.tryParse(donationIdDynamic?.toString() ?? '');

      if (donationId != null) {
        RewardsPage.awardPoints(
          context, // Pass context here
          _currentUserId!,
          'DonationMade',
          10,
          relatedId: donationId,
        );
      } else {
        print("TrackDeliveryScreen: DonationID is null or invalid for awarding points.");
      }
    }
  }

  Future<void> _refreshDeliveryDetails() async {
    if (_currentUserId == null || widget.baseAppUrl.isEmpty || _isFetchingDetails || !mounted) return;

    setState(() => _isFetchingDetails = true);

    String apiUrl = '${widget.baseAppUrl}/user/get_active_delivery_for_user.php';
    try {
      final response = await http.post(Uri.parse(apiUrl), body: {
        'user_id': _currentUserId.toString(),
      }).timeout(const Duration(seconds: 15));

      if (!mounted) return;

      if (response.statusCode == 200) {
        final responseBody = response.body;
        if (responseBody.trim().startsWith('<')) {
          print("HTML error from get_active_delivery_for_user (TrackDeliveryScreen): $responseBody");
          return;
        }
        final data = json.decode(responseBody);

        final successfulCompletionStates = ['Delivered', 'Completed'];
        // This is the status of the delivery this screen instance is specifically tracking
        String lastKnownStatusOfTrackedDelivery = _currentDeliveryDetails['MatchStatus']?.toString() ?? '';


        if (data['success'] == true && data['active_delivery'] != null) {
          Map<String, dynamic> newActiveDeliveryDetails = data['active_delivery'];
          String newActiveDeliveryStatus = newActiveDeliveryDetails['MatchStatus']?.toString() ?? 'Error';

          // Scenario 1: The active delivery IS the one we are tracking
          if (newActiveDeliveryDetails['MatchID'] == _currentDeliveryDetails['MatchID']) {
            bool isNowSuccessfullyComplete = successfulCompletionStates.contains(newActiveDeliveryStatus);
            // Use _previousMatchStatusForPointsAward to check if points were already given for this status transition
            bool wasPreviouslyAwardedOrComplete = successfulCompletionStates.contains(_previousMatchStatusForPointsAward);

            if (isNowSuccessfullyComplete && !wasPreviouslyAwardedOrComplete) {
              _awardDonationPoints(newActiveDeliveryDetails['DonationID']);
            }

            // Update state if details changed
            if (!_mapsAreEqual(_currentDeliveryDetails, newActiveDeliveryDetails)) {
              setState(() {
                _currentDeliveryDetails = newActiveDeliveryDetails;
                _currentMatchStatus = newActiveDeliveryStatus; // Update general display status
              });
            }
            _previousMatchStatusForPointsAward = newActiveDeliveryStatus; // Update for next poll
          }
          // Scenario 2: The active delivery is a NEW one, meaning the one we were tracking is no longer active
          else {
            bool wasTrackedDeliveryKnownCompleted = successfulCompletionStates.contains(lastKnownStatusOfTrackedDelivery);
            bool wasPreviouslyAwardedOrComplete = successfulCompletionStates.contains(_previousMatchStatusForPointsAward);

            if (!wasTrackedDeliveryKnownCompleted && !wasPreviouslyAwardedOrComplete) {
              _awardDonationPoints(_currentDeliveryDetails['DonationID']);
            }
            setState(() {
              // Update display status to reflect that the delivery we *were* tracking has changed/ended.
              _currentMatchStatus = "Tracked Delivery Ended/Changed";
            });
            // The previously tracked delivery is now considered completed for points.
            _previousMatchStatusForPointsAward = "Completed"; // Mark as completed to prevent re-trigger
          }
        }
        // Scenario 3: No active delivery for the user, meaning the one we were tracking is no longer active
        else { // (data['success'] might be true but active_delivery is null, or success is false)
          bool wasTrackedDeliveryKnownCompleted = successfulCompletionStates.contains(lastKnownStatusOfTrackedDelivery);
          bool wasPreviouslyAwardedOrComplete = successfulCompletionStates.contains(_previousMatchStatusForPointsAward);

          if (!wasTrackedDeliveryKnownCompleted && !wasPreviouslyAwardedOrComplete) {
            _awardDonationPoints(_currentDeliveryDetails['DonationID']);
          }
          setState(() {
            _currentMatchStatus = "Tracked Delivery Completed/Cancelled"; // Reflects status of the OLD (tracked) delivery
          });
          _previousMatchStatusForPointsAward = "Completed"; // Mark as completed
        }

      } else {
        print("Error refreshing delivery details: ${response.statusCode}");
      }
    } catch (e) {
      print("Exception refreshing delivery details: $e");
    } finally {
      if (mounted) setState(() => _isFetchingDetails = false);
    }
  }

  bool _mapsAreEqual(Map<String, dynamic>? map1, Map<String, dynamic>? map2) {
    if (map1 == null && map2 == null) return true;
    if (map1 == null || map2 == null) return false;
    if (map1.length != map2.length) return false;
    for (final key in map1.keys) {
      if (!map2.containsKey(key) || map1[key] != map2[key]) {
        return false;
      }
    }
    return true;
  }

  Future<void> _fetchSpecificUnreadCounts() async {
    if (_currentUserId == null ||
        widget.baseAppUrl.isEmpty ||
        _currentDeliveryDetails['MatchID'] == null ||
        _currentDeliveryDetails['RiderID'] == null ||
        !mounted) {
      return;
    }

    int? riderId = int.tryParse(_currentDeliveryDetails['RiderID'].toString());
    if (riderId == null) return;

    final count = await _getUnreadCountForParty(riderId, MessageSenderType.rider);
    if (mounted && _unreadFromRider != count) {
      setState(() {
        _unreadFromRider = count;
      });
    }
  }

  Future<int> _getUnreadCountForParty(int partyId, MessageSenderType partyType) async {
    if (_currentUserId == null) return 0;
    String apiUrl = '${widget.baseAppUrl}/chat/get_unread_count_for_match_party.php';
    try {
      final response = await http.post(
        Uri.parse(apiUrl),
        body: {
          'match_id': _currentDeliveryDetails['MatchID'].toString(),
          'receiver_id': _currentUserId.toString(),
          'receiver_type': senderTypeToString(MessageSenderType.user),
          'sender_id': partyId.toString(),
          'sender_type': senderTypeToString(partyType),
        },
      ).timeout(const Duration(seconds: 8));

      if (mounted && response.statusCode == 200) {
        final responseBody = response.body;
        if (responseBody.trim().startsWith('<')) {
          print("HTML error from get_unread_count_for_match_party (TrackDeliveryScreen): $responseBody");
          return _unreadFromRider; // Return previous count on error
        }
        final data = json.decode(responseBody);
        if (data['success'] == true && data['unread_count'] != null) {
          return int.tryParse(data['unread_count'].toString()) ?? 0;
        }
      }
    } catch (e) {
      print("Error fetching unread for party $partyId ($partyType) in TrackDeliveryScreen: $e");
    }
    return _unreadFromRider; // Return previous count on error
  }

  Future<void> _loadEnv() async {
    try {
      if (!dotenv.isInitialized) await dotenv.load(fileName: ".env");
      if (mounted) {
        _googleApiKey = dotenv.env['GOOGLE_MAPS_API_KEY'] ?? '';
        if (_googleApiKey.isEmpty) {
          _mapErrorMessage = 'Google Maps API Key not found.';
        }
      }
    } catch (e) {
      print("TrackDeliveryScreen: Error loading .env for Google API Key: $e");
      if (mounted) _mapErrorMessage = 'Error loading map configuration.';
    }
  }

  String? _getFullImageUrl(String? relativePath) {
    if (widget.baseAppUrl.isNotEmpty && relativePath != null && relativePath.isNotEmpty) {
      String u = widget.baseAppUrl;
      String p = relativePath.startsWith('/') ? relativePath.substring(1) : relativePath;
      return "$u/$p";
    }
    return null;
  }

  Future<void> _geocodeAddressesAndSetupMap() async {
    if (!mounted) return;
    final String pAddr = _currentDeliveryDetails['Pickup_Location'] ?? '';
    final String dAddr = _currentDeliveryDetails['FoodBankLocation'] ?? _currentDeliveryDetails['Drop_Off_Location'] ?? '';

    if (pAddr.isEmpty || dAddr.isEmpty) {
      if (mounted) {
        setState(() {
          _mapErrorMessage = 'Pickup or Drop-off address is missing.';
        });
      }
      return;
    }

    try {
      List<geocoding.Location> pLocs = await geocoding.locationFromAddress(pAddr);
      List<geocoding.Location> dLocs = await geocoding.locationFromAddress(dAddr);

      if (pLocs.isNotEmpty && dLocs.isNotEmpty && mounted) {
        _pickupLatLng = LatLng(pLocs.first.latitude, pLocs.first.longitude);
        _dropOffLatLng = LatLng(dLocs.first.latitude, dLocs.first.longitude);
        _addMarkers();
        if (_googleApiKey.isNotEmpty) {
          _getPolylines();
        } else {
          print("TrackDeliveryScreen: Google API Key is missing, cannot draw route.");
        }
      } else if (mounted) {
        setState(() => _mapErrorMessage = 'Could not find coordinates for addresses.');
      }
    } catch (e) {
      print("TrackDeliveryScreen: Geocoding error: $e");
      if (mounted) setState(() => _mapErrorMessage = 'Error finding locations on map.');
    }
  }

  void _addMarkers() {
    if(!mounted) return;
    _markers.clear();
    if (_pickupLatLng != null) {
      _markers.add(Marker(
        markerId: const MarkerId('pickup'),
        position: _pickupLatLng!,
        infoWindow: const InfoWindow(title: 'Your Location (Pickup)'),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
      ));
    }
    if (_dropOffLatLng != null) {
      _markers.add(Marker(
        markerId: const MarkerId('dropoff'),
        position: _dropOffLatLng!,
        infoWindow: InfoWindow(title: 'Destination: ${_currentDeliveryDetails['FoodBankName'] ?? 'Food Bank'}'),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
      ));
    }
  }

  Future<void> _getPolylines() async {
    if (_pickupLatLng == null || _dropOffLatLng == null || _googleApiKey.isEmpty || !mounted) return;

    _polylines.clear();
    PolylinePoints polylinePoints = PolylinePoints();
    try {
      PolylineResult result = await polylinePoints.getRouteBetweenCoordinates(
        googleApiKey: _googleApiKey,
        request: PolylineRequest(
          origin: PointLatLng(_pickupLatLng!.latitude, _pickupLatLng!.longitude),
          destination: PointLatLng(_dropOffLatLng!.latitude, _dropOffLatLng!.longitude),
          mode: TravelMode.driving,
        ),
      );

      if (result.points.isNotEmpty && mounted) {
        setState(() {
          _polylines.add(Polyline(
            polylineId: const PolylineId('route'),
            color: Colors.deepPurpleAccent,
            width: 5,
            points: result.points.map((point) => LatLng(point.latitude, point.longitude)).toList(),
          ));
        });
      } else {
        print("TrackDeliveryScreen: Directions API Error - ${result.errorMessage}");
        if (mounted) setState(() => _mapErrorMessage = "Could not draw route. ${result.errorMessage ?? ''}");
      }
    } catch (e) {
      print("TrackDeliveryScreen: Polyline exception: $e");
      if (mounted) setState(() => _mapErrorMessage = "Error drawing route on map.");
    }
  }

  void _onMapCreated(GoogleMapController controller) {
    if(!mounted) return;
    _mapController = controller;
    if (_pickupLatLng != null && _dropOffLatLng != null) {
      LatLngBounds bounds;
      if (_pickupLatLng!.latitude > _dropOffLatLng!.latitude) {
        bounds = LatLngBounds(southwest: _dropOffLatLng!, northeast: _pickupLatLng!);
      } else {
        bounds = LatLngBounds(southwest: _pickupLatLng!, northeast: _dropOffLatLng!);
      }
      bounds = LatLngBounds( // Add padding to bounds
        southwest: LatLng(bounds.southwest.latitude - 0.01, bounds.southwest.longitude - 0.01),
        northeast: LatLng(bounds.northeast.latitude + 0.01, bounds.northeast.longitude + 0.01),
      );
      Future.delayed(const Duration(milliseconds: 50), () { // Delay to ensure map is ready
        if(mounted && _mapController != null) _mapController!.animateCamera(CameraUpdate.newLatLngBounds(bounds, 70.0));
      });
    } else if (_pickupLatLng != null) {
      if(mounted && _mapController != null) _mapController!.animateCamera(CameraUpdate.newLatLngZoom(_pickupLatLng!, 14.0));
    } else if (_dropOffLatLng != null) {
      if(mounted && _mapController != null) _mapController!.animateCamera(CameraUpdate.newLatLngZoom(_dropOffLatLng!, 14.0));
    }
  }

  Future<void> _callRider() async {
    final String? phoneNumber = _currentDeliveryDetails['RiderPhone']?.toString();
    if (phoneNumber != null && phoneNumber.isNotEmpty) {
      final Uri launchUri = Uri(scheme: 'tel', path: phoneNumber);
      if (await canLaunchUrl(launchUri)) {
        await launchUrl(launchUri);
      } else {
        if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not call $phoneNumber')));
      }
    } else {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Rider phone number not available.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final delivery = _currentDeliveryDetails; // Use the latest polled details
    final riderImage = _getFullImageUrl(delivery['RiderProfilePicture']?.toString());
    final riderID = delivery['RiderID'];

    // Use _currentMatchStatus for display as it's updated by polling logic
    String displayStatus = _currentMatchStatus;

    return Scaffold(
      appBar: AppBar(
        title: Text('Track Delivery: D${delivery['DonationID']}'),
        backgroundColor: Theme.of(context).primaryColor,
        foregroundColor: Colors.white,
      ),
      body: Column(
        children: [
          SizedBox(
            height: MediaQuery.of(context).size.height * 0.4,
            child: _isLoadingMap
                ? const Center(child: CircularProgressIndicator())
                : _mapErrorMessage.isNotEmpty
                ? Center(child: Padding(padding: const EdgeInsets.all(16.0), child: Text(_mapErrorMessage, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red, fontSize: 16))))
                : GoogleMap(
              onMapCreated: _onMapCreated,
              initialCameraPosition: CameraPosition(
                target: _pickupLatLng ?? _dropOffLatLng ?? const LatLng(3.1390, 101.6869), // Default to KL
                zoom: 11.0,
              ),
              markers: _markers,
              polylines: _polylines,
              myLocationButtonEnabled: false,
              zoomControlsEnabled: true,
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Status: $displayStatus', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.teal)),
                  const SizedBox(height: 12),
                  Card(
                    elevation: 2,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    child: Padding(
                      padding: const EdgeInsets.all(12.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Rider Information', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                          const Divider(height: 15),
                          Row(
                            children: [
                              CircleAvatar(
                                radius: 25,
                                backgroundImage: riderImage != null ? NetworkImage(riderImage) : null,
                                onBackgroundImageError: riderImage != null ? (e,s)=> print("Rider image err: $e") : null,
                                child: riderImage == null ? const Icon(Icons.delivery_dining, size: 25) : null,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(delivery['RiderName'] ?? 'N/A', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                                    if (delivery['RiderRating'] != null)
                                      Row(
                                        children: [
                                          const Icon(Icons.star, color: Colors.amber, size: 16),
                                          Text(' ${double.tryParse(delivery['RiderRating'].toString())?.toStringAsFixed(1) ?? "N/A"}', style: const TextStyle(fontSize: 13)),
                                        ],
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          if (delivery['RiderVehicleType'] != null || delivery['RiderVehicleNumberPlate'] != null)
                            Text(
                                'Vehicle: ${delivery['RiderVehicleType'] ?? ""} (${delivery['RiderVehicleNumberPlate'] ?? "N/A"})',
                                style: TextStyle(fontSize: 14, color: Colors.grey[700])
                            ),
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              if (delivery['RiderPhone'] != null && delivery['RiderPhone'].toString().isNotEmpty)
                                TextButton.icon(
                                    icon: Icon(Icons.call_outlined, size: 18, color: Theme.of(context).primaryColor),
                                    label: Text("Call Rider", style: TextStyle(color: Theme.of(context).primaryColor)),
                                    onPressed: _callRider,
                                    style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8))
                                ),
                              if (riderID != null && _currentUserId != null)
                                TextButton.icon(
                                    icon: Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        Icon(Icons.chat_bubble_outline, size: 18, color: Theme.of(context).primaryColor),
                                        if (_unreadFromRider > 0)
                                          Positioned(
                                            right: -5, top: -5,
                                            child: Container(
                                              padding: const EdgeInsets.all(1.5),
                                              decoration: BoxDecoration(color: Colors.red, borderRadius: BorderRadius.circular(7)),
                                              constraints: const BoxConstraints(minWidth: 14, minHeight: 14),
                                              child: Text(_unreadFromRider > 9 ? '9+' : '$_unreadFromRider', style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
                                            ),
                                          ),
                                      ],
                                    ),
                                    label: Text("Chat with Rider", style: TextStyle(color: Theme.of(context).primaryColor)),
                                    onPressed: () {
                                      int? targetIdInt = int.tryParse(riderID.toString());
                                      if (targetIdInt == null || _currentUserId == null ) {
                                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Cannot initiate chat. User or Rider ID missing.')));
                                        return;
                                      }

                                      if (mounted && _unreadFromRider > 0) setState(() => _unreadFromRider = 0);

                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (context) => ChatScreen(
                                            matchId: delivery['MatchID'] as int, // Ensure MatchID is int
                                            currentUserId: _currentUserId!,
                                            currentUserType: MessageSenderType.user,
                                            otherPartyId: targetIdInt,
                                            otherPartyType: MessageSenderType.rider,
                                            chatTitle: 'Chat with ${delivery['RiderName'] ?? 'Rider'}',
                                            baseAppUrl: widget.baseAppUrl,
                                          ),
                                        ),
                                      ).then((_) { // Refresh unread count when returning from chat
                                        if (mounted && _currentUserId != null) _fetchSpecificUnreadCounts();
                                      });
                                    },
                                    style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8))
                                ),
                            ],
                          )
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Card(
                    elevation: 2,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    child: Padding(
                      padding: const EdgeInsets.all(12.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Delivery Details', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                          const Divider(height:15),
                          _buildDetailRow(Icons.location_on_outlined, 'Pickup From:', delivery['Pickup_Location'] ?? 'N/A', Colors.orange),
                          _buildDetailRow(Icons.flag_outlined, 'Deliver To:', delivery['FoodBankName'] ?? delivery['Drop_Off_Location'] ?? 'N/A', Colors.green),
                          if (delivery['FoodBankLocation'] != null && delivery['FoodBankName'] != null) // Show FoodBank Address if FB Name is also present
                            Padding(
                              padding: const EdgeInsets.only(left:28.0, top:2, bottom: 4),
                              child: Text(delivery['FoodBankLocation'], style: TextStyle(fontSize: 13, color: Colors.grey[600])),
                            ),
                          if (delivery['ScheduledPickupTime'] != null)
                            _buildDetailRow(Icons.schedule_outlined, 'Scheduled Pickup:', DateFormat('EEE, MMM dd, hh:mm a').format(DateTime.parse(delivery['ScheduledPickupTime'])), Colors.blue),
                          if (delivery['ScheduledDeliveryTime'] != null)
                            _buildDetailRow(Icons.timer_outlined, 'Est. Delivery:', DateFormat('EEE, MMM dd, hh:mm a').format(DateTime.parse(delivery['ScheduledDeliveryTime'])), Colors.cyan),
                          if (delivery['DonationDescription'] != null && delivery['DonationDescription'].toString().isNotEmpty)
                            _buildDetailRow(Icons.notes_outlined, 'Notes:', delivery['DonationDescription'], Colors.grey),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  // Show cancel button only if delivery is not in a final or near-final state
                  if (displayStatus != 'Delivered' && displayStatus != 'PickedUp' && displayStatus != 'Completed' &&
                      displayStatus != 'CancelledByRider' && displayStatus != 'CancelledByUser'  &&
                      !displayStatus.toLowerCase().contains("ended") &&
                      !displayStatus.toLowerCase().contains("completed")  &&
                      !displayStatus.toLowerCase().contains("cancelled"))
                    Center(
                      child: ElevatedButton(
                        onPressed: () {
                          // Implement cancel functionality: show confirmation dialog, then call API
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Cancel functionality not yet fully implemented.")));
                        },
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.red[400]),
                        child: const Text('Cancel Delivery', style: TextStyle(color: Colors.white)),
                      ),
                    ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRow(IconData icon, String label, String value, Color iconColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: iconColor),
          const SizedBox(width: 10),
          Text('$label ', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: Colors.grey[800])),
          Expanded(child: Text(value, style: TextStyle(fontSize: 14, color: Colors.grey[700]))),
        ],
      ),
    );
  }
}