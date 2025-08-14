// fb_track_delivery_screen.dart
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geocoding/geocoding.dart' as geocoding;
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:waste_less_chef/foodbank/foodbank_session_manager.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_polyline_points/flutter_polyline_points.dart';
import 'package:waste_less_chef/chat/chat_screen.dart';
import 'package:waste_less_chef/chat/chat_models.dart';

class FbTrackDeliveryScreen extends StatefulWidget {
  final Map<String, dynamic> initialDonationDetails;
  final String baseAppUrl;
  final String baseServerUrl;

  const FbTrackDeliveryScreen({
    super.key,
    required this.initialDonationDetails,
    required this.baseAppUrl,
    required this.baseServerUrl,
  });

  @override
  State<FbTrackDeliveryScreen> createState() => _FbTrackDeliveryScreenState();
}

class _FbTrackDeliveryScreenState extends State<FbTrackDeliveryScreen> {
  GoogleMapController? _mapController;
  Set<Marker> _markers = {};
  Set<Polyline> _polylines = {};
  LatLng? _pickupLatLng;
  LatLng? _dropOffLatLng;

  late Map<String, dynamic> _currentDonationDetails;
  String _currentDisplayStatus = 'Fetching...';
  bool _isLoadingMap = true;
  bool _isFetchingDetails = false;
  bool _isUpdatingStatus = false;
  String _mapErrorMessage = '';
  String _googleApiKey = '';

  int? _currentFoodbankId;
  int _unreadFromRider = 0;
  Timer? _unreadChatPollingTimer;
  Timer? _statusPollingTimer;

  static const Color primaryColor = Color(0xFF5A8F7B);
  static const Color accentColor = Color(0xFF4A7C6A);
  static const Color textColorPrimary = Colors.black87;
  static const Color textColorSecondary = Colors.black54;
  static const Color errorColor = Colors.redAccent;
  static const Color successColor = Colors.green;

  // Controllers for the tip dialog
  final TextEditingController _tipController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _currentDonationDetails = Map<String, dynamic>.from(widget.initialDonationDetails);
    _updateDisplayStatus();
    _initializeScreen();
  }

  Future<void> _initializeScreen() async {
    await _loadEnv();
    _currentFoodbankId = await FoodbankSessionManager.getFoodbankId();

    if (mounted) {
      await _refreshDonationDetails(isInitialFetch: true);
      await _geocodeAddressesAndSetupMap();

      if (_currentDonationDetails['RiderID'] != null) {
        await _fetchRiderUnreadCount();
      }
      _startPollingTimers();
      setState(() => _isLoadingMap = false);
    }
  }

  @override
  void dispose() {
    _unreadChatPollingTimer?.cancel();
    _statusPollingTimer?.cancel();
    _mapController?.dispose();
    _tipController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _startPollingTimers() {
    if (_currentDonationDetails['RiderID'] != null) {
      _startRiderUnreadChatPolling();
    }
    _startStatusPolling();
  }

  void _updateDisplayStatus() {
    String donationStatus = _currentDonationDetails['DonationStatus']?.toString() ?? 'Unknown';
    String? matchStatus = _currentDonationDetails['MatchStatus']?.toString();

    if (matchStatus != null && matchStatus.isNotEmpty) {
      switch (matchStatus.toLowerCase()) {
        case 'accepted': _currentDisplayStatus = "Rider Assigned"; break;
        case 'pickedup': _currentDisplayStatus = "Rider En Route"; break;
        case 'delivered': _currentDisplayStatus = "Delivered by Rider"; break;
        case 'cancelledbyrider': _currentDisplayStatus = "Cancelled by Rider"; break;
        default: _currentDisplayStatus = "Rider: $matchStatus";
      }
    } else {
      switch (donationStatus.toLowerCase()) {
        case 'pending': _currentDisplayStatus = "Pending Confirmation"; break;
        case 'confirmedbyfoodbank': _currentDisplayStatus = "Awaiting Rider Assignment"; break;
        case 'awaitingpickup': _currentDisplayStatus = "Awaiting Rider Pickup"; break;
        case 'inprogress': _currentDisplayStatus = "Delivery In Progress"; break;
        case 'completed': _currentDisplayStatus = "Donation Completed"; break;
        case 'cancelled': _currentDisplayStatus = "Donation Cancelled"; break;
        case 'cancelledbyfoodbank': _currentDisplayStatus = "Cancelled by Foodbank"; break;
        default: _currentDisplayStatus = donationStatus;
      }
    }
  }

  void _startRiderUnreadChatPolling() {
    _unreadChatPollingTimer?.cancel();
    _unreadChatPollingTimer = Timer.periodic(const Duration(seconds: 10), (timer) {
      if (mounted && _currentFoodbankId != null && _currentDonationDetails['RiderID'] != null && ModalRoute.of(context)?.isCurrent == true) {
        _fetchRiderUnreadCount();
      }
    });
  }

  void _startStatusPolling() {
    _statusPollingTimer?.cancel();
    _statusPollingTimer = Timer.periodic(const Duration(seconds: 20), (timer) {
      if (mounted && _currentFoodbankId != null && ModalRoute.of(context)?.isCurrent == true) {
        final currentMatchStatus = _currentDonationDetails['MatchStatus']?.toString().toLowerCase();
        if (currentMatchStatus != 'delivered' && !currentMatchStatus!.contains('cancel')) {
          _refreshDonationDetails(isInitialFetch: false);
        } else {
          timer.cancel();
        }
      }
    });
  }

  Future<void> _refreshDonationDetails({bool isInitialFetch = true}) async {
    if (_currentFoodbankId == null || widget.baseAppUrl.isEmpty || !mounted) return;

    if (isInitialFetch) {
      setState(() => _isFetchingDetails = true);
    }

    String apiUrl = '${widget.baseAppUrl}foodbank/get_donation_tracking_details.php';
    try {
      final response = await http.post(Uri.parse(apiUrl), body: {
        'foodbank_id': _currentFoodbankId.toString(),
        'donation_id': _currentDonationDetails['DonationID'].toString(),
      }).timeout(const Duration(seconds: 15));

      if (mounted && response.statusCode == 200) {
        final responseBody = response.body;
        if (responseBody.trim().startsWith('<')) {
          return;
        }
        final data = json.decode(responseBody);
        if (data['success'] == true && data['details'] != null) {
          if (json.encode(_currentDonationDetails) != json.encode(data['details'])) {
            setState(() {
              _currentDonationDetails = data['details'];
              _updateDisplayStatus();
            });
          }
        }
      }
    } catch (e) {
      // silent catch
    } finally {
      if (mounted && isInitialFetch) {
        setState(() => _isFetchingDetails = false);
      }
    }
  }

  Future<void> _fetchRiderUnreadCount() async {
    if (_currentFoodbankId == null || widget.baseAppUrl.isEmpty || _currentDonationDetails['MatchID'] == null || _currentDonationDetails['RiderID'] == null || !mounted) {
      return;
    }
    int? riderId = int.tryParse(_currentDonationDetails['RiderID'].toString());
    if (riderId != null) {
      final count = await _getUnreadCountForParty(riderId, MessageSenderType.rider);
      if (mounted && _unreadFromRider != count) {
        setState(() => _unreadFromRider = count);
      }
    }
  }

  Future<int> _getUnreadCountForParty(int partyId, MessageSenderType partyType) async {
    if (_currentFoodbankId == null || _currentDonationDetails['MatchID'] == null) return 0;
    String apiUrl = '${widget.baseAppUrl}chat/get_unread_count_for_match_party.php';
    try {
      final response = await http.post(
        Uri.parse(apiUrl),
        body: {
          'match_id': _currentDonationDetails['MatchID'].toString(),
          'receiver_id': _currentFoodbankId.toString(),
          'receiver_type': senderTypeToString(MessageSenderType.foodbank),
          'sender_id': partyId.toString(),
          'sender_type': senderTypeToString(partyType),
        },
      ).timeout(const Duration(seconds: 8));

      if (mounted && response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['success'] == true && data['unread_count'] != null) {
          return int.tryParse(data['unread_count'].toString()) ?? 0;
        }
      }
    } catch (e) {
      // silent catch
    }
    return _unreadFromRider;
  }

  Future<void> _loadEnv() async {
    try {
      if (!dotenv.isInitialized) await dotenv.load(fileName: ".env");
      if (mounted) {
        _googleApiKey = dotenv.env['GOOGLE_MAPS_API_KEY'] ?? '';
        if (_googleApiKey.isEmpty) _mapErrorMessage = 'Google Maps API Key not found.';
      }
    } catch (e) {
      if (mounted) _mapErrorMessage = 'Error loading map configuration.';
    }
  }

  String? _getFullImageUrl(String? relativePath) {
    if (widget.baseServerUrl.isNotEmpty && relativePath != null && relativePath.isNotEmpty) {
      String path = relativePath.startsWith('/') ? relativePath.substring(1) : relativePath;
      return "${widget.baseServerUrl}/waste_less_chef/$path";
    }
    return null;
  }

  Future<void> _geocodeAddressesAndSetupMap() async {
    if (!mounted) return;
    setState(() => _mapErrorMessage = '');

    final String pAddr = _currentDonationDetails['Pickup_Location'] ?? '';
    final String dAddr = _currentDonationDetails['FoodbankSelfLocation'] ?? '';

    if (pAddr.isEmpty || dAddr.isEmpty) {
      if(mounted) setState(() => _mapErrorMessage = 'Pickup or Drop-off address is missing.');
      return;
    }

    try {
      List<geocoding.Location> pLocs = await geocoding.locationFromAddress(pAddr).timeout(const Duration(seconds: 10));
      List<geocoding.Location> dLocs = await geocoding.locationFromAddress(dAddr).timeout(const Duration(seconds: 10));

      if (pLocs.isNotEmpty && dLocs.isNotEmpty && mounted) {
        _pickupLatLng = LatLng(pLocs.first.latitude, pLocs.first.longitude);
        _dropOffLatLng = LatLng(dLocs.first.latitude, dLocs.first.longitude);
        _addMarkers();
        if (_googleApiKey.isNotEmpty) _getPolylines();
        _zoomToFitMarkers();
      } else if (mounted) {
        setState(() => _mapErrorMessage = 'Could not find coordinates for one or both addresses.');
      }
    } catch (e) {
      if (mounted) setState(() => _mapErrorMessage = 'Error finding locations: Check addresses or network.');
    }
  }

  void _zoomToFitMarkers() {
    if (!mounted || _mapController == null) return;
    List<LatLng> pointsToFit = [_pickupLatLng, _dropOffLatLng].whereType<LatLng>().toList();
    if (pointsToFit.isEmpty) return;

    if (pointsToFit.length == 1) {
      _mapController!.animateCamera(CameraUpdate.newLatLngZoom(pointsToFit.first, 15.0));
    } else {
      LatLngBounds bounds = _boundsFromLatLngList(pointsToFit);
      _mapController!.animateCamera(CameraUpdate.newLatLngBounds(bounds, 70.0));
    }
  }

  LatLngBounds _boundsFromLatLngList(List<LatLng> list) {
    double? x0, x1, y0, y1;
    for (LatLng latLng in list) {
      if (x0 == null) {
        x0 = x1 = latLng.latitude;
        y0 = y1 = latLng.longitude;
      } else {
        if (latLng.latitude > x1!) x1 = latLng.latitude;
        if (latLng.latitude < x0) x0 = latLng.latitude;
        if (latLng.longitude > y1!) y1 = latLng.longitude;
        if (latLng.longitude < y0!) y0 = latLng.longitude;
      }
    }
    return LatLngBounds(northeast: LatLng(x1!, y1!), southwest: LatLng(x0!, y0!));
  }

  void _addMarkers() {
    if (!mounted) return;
    _markers.clear();
    if (_pickupLatLng != null) {
      _markers.add(Marker(
        markerId: const MarkerId('pickup'), position: _pickupLatLng!,
        infoWindow: InfoWindow(title: 'Pickup: ${_currentDonationDetails['DonatorUsername'] ?? 'Donor'}'),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
      ));
    }
    if (_dropOffLatLng != null) {
      _markers.add(Marker(
        markerId: const MarkerId('dropoff'), position: _dropOffLatLng!,
        infoWindow: InfoWindow(title: 'Deliver To: ${_currentDonationDetails['FoodbankName'] ?? 'Our Foodbank'}'),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
      ));
    }
    if(mounted) setState(() {});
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
            polylineId: const PolylineId('route'), color: accentColor, width: 6,
            points: result.points.map((p) => LatLng(p.latitude, p.longitude)).toList(),
          ));
        });
      }
    } catch (e) {
      // silent catch
    }
  }

  void _onMapCreated(GoogleMapController controller) {
    if (!mounted) return;
    _mapController = controller;
    _zoomToFitMarkers();
  }

  Future<void> _callParty(String? phoneNumber, String partyName) async {
    if (phoneNumber != null && phoneNumber.isNotEmpty) {
      final Uri launchUri = Uri(scheme: 'tel', path: phoneNumber);
      if (!await launchUrl(launchUri)) {
        if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not call $partyName')));
      }
    } else {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$partyName phone number not available.')));
    }
  }

  Future<void> _updateDonationStatusByFoodbank(String newStatus, String successMessage, String failureMessagePrefix) async {
    if (_currentFoodbankId == null || widget.baseAppUrl.isEmpty || !mounted) return;
    setState(() => _isUpdatingStatus = true);

    String apiUrl = '${widget.baseAppUrl}foodbank/update_donation_status.php';
    try {
      final response = await http.post(Uri.parse(apiUrl), body: {
        'foodbank_id': _currentFoodbankId.toString(),
        'donation_id': _currentDonationDetails['DonationID'].toString(),
        'new_status': newStatus,
      }).timeout(const Duration(seconds: 15));

      if (mounted) {
        final data = json.decode(response.body);
        if (response.statusCode == 200 && data['success'] == true) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(successMessage), backgroundColor: successColor));
          await _refreshDonationDetails();
        } else {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$failureMessagePrefix: ${data['message'] ?? 'Unknown error'}'), backgroundColor: errorColor));
        }
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$failureMessagePrefix: ${e.toString()}'), backgroundColor: errorColor));
    } finally {
      if (mounted) setState(() => _isUpdatingStatus = false);
    }
  }

  void _showTipDialog() {
    _tipController.clear();
    _passwordController.clear();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Give a Tip'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: _tipController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    // *** MODIFIED: Changed $ to RM ***
                    prefixText: 'RM ',
                    labelText: 'Tip Amount',
                    hintText: 'e.g., 5.00',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _passwordController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Enter Your Password',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.lock_outline),
                  ),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              child: const Text('Cancel'),
              onPressed: () => Navigator.of(context).pop(),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: primaryColor),
              child: const Text('Confirm & Tip', style: TextStyle(color: Colors.white)),
              onPressed: () {
                final double? tipAmount = double.tryParse(_tipController.text);
                final String password = _passwordController.text;

                if (tipAmount == null || tipAmount <= 0) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('Please enter a valid, positive tip amount.'),
                    backgroundColor: errorColor,
                  ));
                  return;
                }
                if (password.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('Please enter your password to confirm.'),
                    backgroundColor: errorColor,
                  ));
                  return;
                }

                Navigator.of(context).pop();
                _submitTip(tipAmount, password);
              },
            ),
          ],
        );
      },
    );
  }

  Future<void> _submitTip(double tipAmount, String password) async {
    if (_currentFoodbankId == null || !mounted) return;
    setState(() => _isUpdatingStatus = true);

    final String apiUrl = '${widget.baseAppUrl}foodbank/give_tip.php';
    try {
      final response = await http.post(Uri.parse(apiUrl), body: {
        'foodbank_id': _currentFoodbankId.toString(),
        'match_id': _currentDonationDetails['MatchID'].toString(),
        'rider_id': _currentDonationDetails['RiderID'].toString(),
        'tip_amount': tipAmount.toString(),
        'password': password,
      }).timeout(const Duration(seconds: 20));

      if (mounted) {
        final data = json.decode(response.body);
        if (response.statusCode == 200 && data['success'] == true) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(data['message'] ?? 'Successfully tipped!'),
            backgroundColor: successColor,
          ));
          await _refreshDonationDetails();
        } else {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Failed to give tip: ${data['message'] ?? 'Server error'}'),
            backgroundColor: errorColor,
          ));
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('An error occurred: ${e.toString()}'),
          backgroundColor: errorColor,
        ));
      }
    } finally {
      if (mounted) setState(() => _isUpdatingStatus = false);
    }
  }

  void _confirmDonationAction() {
    _updateDonationStatusByFoodbank(
        'ConfirmedByFoodbank',
        'Donation D${_currentDonationDetails['DonationID']} confirmed and now available for riders!',
        'Failed to confirm donation'
    );
  }

  void _rejectDonationAction() async {
    bool? confirmReject = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reject Donation'),
        content: Text('Are you sure you want to reject Donation D${_currentDonationDetails['DonationID']}?'),
        actions: <Widget>[
          TextButton(child: const Text('Cancel'), onPressed: () => Navigator.of(ctx).pop(false)),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: errorColor),
            child: const Text('Reject Donation'),
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (confirmReject == true) {
      _updateDonationStatusByFoodbank(
          'CancelledByFoodbank',
          'Donation D${_currentDonationDetails['DonationID']} has been rejected.',
          'Failed to reject donation'
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final donation = _currentDonationDetails;
    final donorImage = _getFullImageUrl(donation['DonatorProfileImage']?.toString());
    final riderImage = _getFullImageUrl(donation['RiderProfilePicture']?.toString());
    final currentMatchStatus = donation['MatchStatus']?.toString().toLowerCase();
    final currentDonationStatus = donation['DonationStatus']?.toString().toLowerCase();
    final bool canConfirmOrReject = currentDonationStatus == 'pending';

    final bool isDelivered = currentMatchStatus == 'delivered';
    final double tipGiven = double.tryParse(donation['TipAmount']?.toString() ?? '0.0') ?? 0.0;
    final bool canTip = isDelivered && tipGiven == 0.0 && donation['RiderID'] != null;

    return Scaffold(
      appBar: AppBar(
        title: Text('Donation D${donation['DonationID']}'),
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
      ),
      body: AbsorbPointer(
        absorbing: _isUpdatingStatus,
        child: Column(
          children: [
            SizedBox(
              height: MediaQuery.of(context).size.height * 0.32,
              child: _isLoadingMap
                  ? const Center(child: CircularProgressIndicator(color: primaryColor))
                  : _mapErrorMessage.isNotEmpty
                  ? Center(child: Padding(padding: const EdgeInsets.all(16.0), child: Text(_mapErrorMessage, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red, fontSize: 16))))
                  : GoogleMap(
                onMapCreated: _onMapCreated,
                initialCameraPosition: CameraPosition(target: _pickupLatLng ?? const LatLng(3.1390, 101.6869), zoom: 11.0),
                markers: _markers,
                polylines: _polylines,
                zoomControlsEnabled: true,
              ),
            ),
            Expanded(
              child: Opacity(
                opacity: _isUpdatingStatus ? 0.5 : 1.0,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16,16,16,80),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Chip(
                          label: Text(_currentDisplayStatus, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
                          backgroundColor: primaryColor,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        ),
                      ),
                      const SizedBox(height: 16),
                      _buildPartyInfoCard(
                        title: 'Donor Information',
                        name: donation['DonatorUsername'] ?? 'N/A',
                        imageUrl: donorImage,
                        iconFallback: Icons.person_outline,
                        phone: donation['DonatorPhone']?.toString(),
                        additionalInfo: "Pickup From: ${donation['Pickup_Location'] ?? 'N/A'}",
                      ),
                      if (donation['RiderID'] != null) ...[
                        const SizedBox(height: 16),
                        _buildPartyInfoCard(
                            title: 'Assigned Rider',
                            name: donation['RiderName'] ?? 'N/A',
                            imageUrl: riderImage,
                            iconFallback: Icons.delivery_dining_outlined,
                            phone: donation['RiderPhone']?.toString(),
                            onCall: () => _callParty(donation['RiderPhone']?.toString(), "Rider"),
                            onChat: () {
                              if(_currentFoodbankId == null || donation['MatchID'] == null) return;
                              int? riderId = int.tryParse(donation['RiderID'].toString());
                              if (riderId == null) return;
                              if (mounted && _unreadFromRider > 0) setState(() => _unreadFromRider = 0);
                              Navigator.push(context, MaterialPageRoute(builder: (context) => ChatScreen(
                                matchId: donation['MatchID'] as int,
                                currentUserId: _currentFoodbankId!,
                                currentUserType: MessageSenderType.foodbank,
                                otherPartyId: riderId,
                                otherPartyType: MessageSenderType.rider,
                                chatTitle: 'Chat with ${donation['RiderName'] ?? 'Rider'}',
                                baseAppUrl: widget.baseAppUrl,
                              ))).then((_) => _fetchRiderUnreadCount());
                            },
                            unreadCount: _unreadFromRider,
                            additionalInfo: "Vehicle: ${donation['RiderVehicleType'] ?? ''} (${donation['RiderVehicleNumberPlate'] ?? 'N/A'})",
                            rating: donation['RiderRating'] != null ? double.tryParse(donation['RiderRating'].toString()) : null,
                            tipAmount: tipGiven
                        ),
                      ],
                      const SizedBox(height: 16),
                      _buildDonationItemDetailsCard(donation),
                      const SizedBox(height: 20),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: _isUpdatingStatus
          ? const CircularProgressIndicator(color: primaryColor)
          : canConfirmOrReject
          ? Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16.0),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.cancel_outlined),
                label: const Text("Reject"),
                style: OutlinedButton.styleFrom(
                    foregroundColor: errorColor, side: const BorderSide(color: errorColor),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)
                ),
                onPressed: _rejectDonationAction,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ElevatedButton.icon(
                icon: const Icon(Icons.check_circle_outline, color: Colors.white),
                label: const Text("Confirm", style: TextStyle(color: Colors.white)),
                style: ElevatedButton.styleFrom(
                    backgroundColor: primaryColor,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)
                ),
                onPressed: _confirmDonationAction,
              ),
            ),
          ],
        ),
      )
          : canTip
          ? ElevatedButton.icon(
        icon: const Icon(Icons.card_giftcard, color: Colors.white),
        label: const Text("Thank the Rider with a Tip", style: TextStyle(color: Colors.white)),
        style: ElevatedButton.styleFrom(
            backgroundColor: successColor,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)
        ),
        onPressed: _showTipDialog,
      )
          : null,
    );
  }

  Widget _buildPartyInfoCard({
    required String title, required String name, String? imageUrl,
    required IconData iconFallback, String? phone, VoidCallback? onCall,
    VoidCallback? onChat, int unreadCount = 0, String? additionalInfo, double? rating,
    double? tipAmount,
  }) {
    return Card(
      elevation: 2.0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 4.0),
                  child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: textColorPrimary)),
                ),
                if (tipAmount != null && tipAmount > 0)
                  Chip(
                    avatar: Icon(Icons.check_circle, color: Colors.white, size: 16),
                    label: Text(
                      // *** MODIFIED: Changed $ to RM ***
                      'Tip Sent: RM${tipAmount.toStringAsFixed(2)}',
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                    backgroundColor: successColor.withOpacity(0.9),
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
              ],
            ),
            const Divider(thickness: 0.7, height: 12),
            Row(
              children: [
                CircleAvatar(
                  radius: 26, backgroundColor: Colors.grey[200],
                  backgroundImage: imageUrl != null && imageUrl.isNotEmpty ? NetworkImage(imageUrl) : null,
                  child: (imageUrl == null || imageUrl.isEmpty) ? Icon(iconFallback, size: 26, color: Colors.grey[500]) : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: textColorPrimary)),
                      if (rating != null)
                        Row(
                          children: [
                            Icon(Icons.star_rounded, color: Colors.amber.shade700, size: 16),
                            const SizedBox(width: 3),
                            Text(rating.toStringAsFixed(1), style: TextStyle(fontSize: 13, color: textColorSecondary, fontWeight: FontWeight.w500)),
                          ],
                        ),
                      if (additionalInfo != null && additionalInfo.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4.0),
                          child: Text(additionalInfo, style: TextStyle(fontSize: 13, color: textColorSecondary), maxLines: 2),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (onCall != null || onChat != null) ...[
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (onCall != null && phone != null && phone.isNotEmpty)
                    TextButton.icon(
                      icon: Icon(Icons.call_outlined, size: 18, color: accentColor), label: const Text("Call"),
                      style: TextButton.styleFrom(foregroundColor: accentColor),
                      onPressed: onCall,
                    ),
                  if (onChat != null) ...[
                    if (onCall != null && phone != null && phone.isNotEmpty) const SizedBox(width: 8),
                    TextButton.icon(
                      icon: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Icon(Icons.chat_bubble_outline_rounded, size: 18, color: accentColor),
                          if (unreadCount > 0)
                            Positioned(
                              right: -7, top: -7,
                              child: Container(
                                padding: const EdgeInsets.all(2.5),
                                decoration: BoxDecoration(color: Colors.redAccent, shape: BoxShape.circle),
                                constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                                child: Text('$unreadCount', style: const TextStyle(color: Colors.white, fontSize: 9), textAlign: TextAlign.center),
                              ),
                            ),
                        ],
                      ),
                      label: const Text("Chat"),
                      style: TextButton.styleFrom(foregroundColor: accentColor),
                      onPressed: onChat,
                    ),
                  ]
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDonationItemDetailsCard(Map<String, dynamic> donation) {
    DateTime? donationDateTime = donation['DonationCreatedAt'] != null ? DateTime.tryParse(donation['DonationCreatedAt'])?.toLocal() : null;
    DateTime? scheduledPickup = donation['ScheduledPickupTime'] != null ? DateTime.tryParse(donation['ScheduledPickupTime'])?.toLocal() : null;
    DateTime? actualPickup = donation['ActualPickupTime'] != null ? DateTime.tryParse(donation['ActualPickupTime'])?.toLocal() : null;
    DateTime? actualDelivery = donation['ActualDeliveryTime'] != null ? DateTime.tryParse(donation['ActualDeliveryTime'])?.toLocal() : null;

    final List<dynamic> items = donation['items'] ?? [];

    return Card(
      elevation: 2.0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Donation Summary', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: textColorPrimary)),
            const Divider(thickness: 0.7, height: 12),

            if (donationDateTime != null)
              _buildDetailRow(Icons.event_available_outlined, 'Donated On:', DateFormat('MMM dd, yyyy, hh:mm a').format(donationDateTime), accentColor),

            if (_isFetchingDetails && items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24.0),
                child: Center(child: CircularProgressIndicator(color: primaryColor)),
              )
            else if (items.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text("Items Included:", style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: textColorPrimary)),
              const SizedBox(height: 4),
              for (var item in items)
                Padding(
                  padding: const EdgeInsets.only(left: 8.0, top: 5, right: 8.0, bottom: 3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text("• ", style: TextStyle(fontSize: 14, color: textColorPrimary, fontWeight: FontWeight.bold)),
                      Expanded(
                        child: Text(
                          "${item['ItemName'] ?? 'Unknown Item'}",
                          style: const TextStyle(fontSize: 14, color: textColorPrimary, fontWeight: FontWeight.w500),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        "Qty: ${item['Quantity']}",
                        textAlign: TextAlign.end,
                        style: TextStyle(fontSize: 13, color: textColorSecondary),
                      ),
                    ],
                  ),
                ),
            ],

            if (donation['Description'] != null && donation['Description'].toString().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12.0),
                child: _buildDetailRow(Icons.notes_outlined, 'Donor Notes:', donation['Description'], textColorSecondary),
              ),

            const SizedBox(height: 12),
            const Text('Delivery Timeline', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: textColorPrimary)),
            const SizedBox(height: 5),
            if (scheduledPickup != null)
              _buildDetailRow(Icons.schedule_send_outlined, 'Est. Pickup:', DateFormat('MMM dd, hh:mm a').format(scheduledPickup), accentColor),
            if (actualPickup != null)
              _buildDetailRow(Icons.directions_walk_outlined, 'Picked Up At:', DateFormat('MMM dd, hh:mm a').format(actualPickup), Colors.green.shade700),
            if (donation['ScheduledDeliveryTime'] != null)
              _buildDetailRow(Icons.schedule_outlined, 'Est. Delivery:', DateFormat('MMM dd, hh:mm a').format(DateTime.parse(donation['ScheduledDeliveryTime'])), Colors.blueGrey),
            if (actualDelivery != null)
              _buildDetailRow(Icons.task_alt_outlined, 'Delivered At:', DateFormat('MMM dd, hh:mm a').format(actualDelivery), Colors.green.shade700),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailRow(IconData icon, String label, String value, Color iconColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: iconColor),
          const SizedBox(width: 10),
          Text('$label ', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: textColorSecondary)),
          Expanded(child: Text(value, style: TextStyle(fontSize: 14, color: textColorPrimary))),
        ],
      ),
    );
  }
}