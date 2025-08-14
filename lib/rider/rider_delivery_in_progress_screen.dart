//rider_delivery_in_progress_screen.dart
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geocoding/geocoding.dart' as geocoding;
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:waste_less_chef/rider/rider_session_manager.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_polyline_points/flutter_polyline_points.dart';

import 'package:waste_less_chef/chat/chat_screen.dart';
import 'package:waste_less_chef/chat/chat_models.dart';

class RiderDeliveryInProgressScreen extends StatefulWidget {
  final Map<String, dynamic> deliveryDetails;
  final int matchId;
  final String serverBaseUrl;
  final String appBaseImageUrl;

  const RiderDeliveryInProgressScreen({
    super.key,
    required this.deliveryDetails,
    required this.matchId,
    required this.serverBaseUrl,
    required this.appBaseImageUrl,
  });

  @override
  State<RiderDeliveryInProgressScreen> createState() =>
      _RiderDeliveryInProgressScreenState();
}

class _RiderDeliveryInProgressScreenState
    extends State<RiderDeliveryInProgressScreen> {
  GoogleMapController? _mapController;
  Set<Marker> _markers = {};
  Set<Polyline> _polylines = {};
  LatLng? _pickupLatLng;
  LatLng? _dropOffLatLng;
  String _currentMatchStatus = 'Accepted';
  bool _isLoading = true;
  bool _isUpdatingStatus = false;
  String _errorMessage = '';
  String _googleApiKey = '';
  String _updateStatusApiUrl = '';
  DateTime? _scheduledPickupTime;
  DateTime? _scheduledDeliveryTime;

  int _unreadFromUser = 0;
  int _unreadFromFoodbank = 0;
  Timer? _unreadPollingTimer;
  int? _currentRiderId;

  @override
  void initState() {
    super.initState();
    _currentMatchStatus =
        widget.deliveryDetails['MatchStatus']?.toString() ?? 'Accepted';
    _parseScheduledTimes();
    _initializeScreenData();
  }

  Future<void> _initializeScreenData() async {
    _currentRiderId = await _getCurrentRiderId();
    await _loadConfigAndSetup();
    if (mounted && _currentRiderId != null) {
      await _fetchSpecificUnreadCounts();
      _startUnreadPollingForMatch();
    }
  }

  @override
  void dispose() {
    _unreadPollingTimer?.cancel();
    super.dispose();
  }

  void _startUnreadPollingForMatch() {
    _unreadPollingTimer?.cancel();
    _unreadPollingTimer = Timer.periodic(const Duration(seconds: 10), (timer) {
      if (mounted && _currentRiderId != null && ModalRoute.of(context)?.isCurrent == true) {
        _fetchSpecificUnreadCounts();
      }
    });
  }

  Future<void> _fetchSpecificUnreadCounts() async {
    if (_currentRiderId == null || widget.serverBaseUrl.isEmpty || !mounted) return;

    bool userCountChanged = false;
    bool foodbankCountChanged = false;

    if (widget.deliveryDetails['DonatorUserID'] != null) {
      int? donatorId = int.tryParse(widget.deliveryDetails['DonatorUserID'].toString());
      if (donatorId != null) {
        final count = await _getUnreadCountForParty(donatorId, MessageSenderType.user);
        if (mounted && _unreadFromUser != count) {
          _unreadFromUser = count;
          userCountChanged = true;
        }
      }
    }

    if (widget.deliveryDetails['FoodBankIDForChat'] != null) {
      int? foodbankId = int.tryParse(widget.deliveryDetails['FoodBankIDForChat'].toString());
      if (foodbankId != null) {
        final count = await _getUnreadCountForParty(foodbankId, MessageSenderType.foodbank);
        if (mounted && _unreadFromFoodbank != count) {
          _unreadFromFoodbank = count;
          foodbankCountChanged = true;
        }
      }
    }
    if ((userCountChanged || foodbankCountChanged) && mounted) {
      setState(() {});
    }
  }

  Future<int> _getUnreadCountForParty(int partyId, MessageSenderType partyType) async {
    if (_currentRiderId == null) return 0;
    String apiUrl = '${widget.serverBaseUrl}chat/get_unread_count_for_match_party.php';
    try {
      final response = await http.post(
        Uri.parse(apiUrl),
        body: {
          'match_id': widget.matchId.toString(),
          'receiver_id': _currentRiderId.toString(),
          'receiver_type': senderTypeToString(MessageSenderType.rider),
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
    return (partyType == MessageSenderType.user) ? _unreadFromUser : _unreadFromFoodbank;
  }

  void _parseScheduledTimes() {
    if (widget.deliveryDetails['ScheduledPickupTime'] != null) {
      _scheduledPickupTime = DateTime.tryParse(widget.deliveryDetails['ScheduledPickupTime'].toString());
    }
    if (widget.deliveryDetails['ScheduledDeliveryTime'] != null) {
      _scheduledDeliveryTime = DateTime.tryParse(widget.deliveryDetails['ScheduledDeliveryTime'].toString());
    }
  }

  Future<void> _loadConfigAndSetup() async {
    await _loadEnv();
    _deriveUpdateStatusApiUrl();
    await _geocodeAddressesAndSetupMap();
    if (mounted && _isLoading) setState(() => _isLoading = false);
  }

  Future<int?> _getCurrentRiderId() async { return await RiderSessionManager.getRiderId(); }

  Future<void> _loadEnv() async {
    try {
      if (!dotenv.isInitialized) await dotenv.load(fileName: ".env");
      if (mounted) _googleApiKey = dotenv.env['GOOGLE_MAPS_API_KEY'] ?? '';
    } catch (e) { print("Error loading .env for Google API Key: $e"); }
  }

  void _deriveUpdateStatusApiUrl() {
    if (widget.serverBaseUrl.isNotEmpty) {
      _updateStatusApiUrl = '${widget.serverBaseUrl}rider/update_rider_delivery_status.php';
    }
  }

  String? _getFullImageUrl(String? relativePath) {
    if (widget.appBaseImageUrl.isNotEmpty && relativePath != null && relativePath.isNotEmpty) {
      String u = widget.appBaseImageUrl; if(!u.endsWith('/')) u+='/';
      String p = relativePath; if(p.startsWith('/')) p=p.substring(1); return u+p;
    } return null;
  }

  Future<void> _geocodeAddressesAndSetupMap() async {
    final String pAddr = widget.deliveryDetails['Pickup_Location'] ?? '';
    final String dAddr = widget.deliveryDetails['FoodBankLocation'] ?? widget.deliveryDetails['Drop_Off_Location'] ?? '';
    if (pAddr.isEmpty || dAddr.isEmpty) { if(mounted) setState(() {_errorMessage = 'Address missing.'; if(_isLoading) _isLoading = false;}); return; }
    try {
      List<geocoding.Location> pLocs = await geocoding.locationFromAddress(pAddr);
      List<geocoding.Location> dLocs = await geocoding.locationFromAddress(dAddr);
      if (pLocs.isNotEmpty && dLocs.isNotEmpty && mounted) {
        _pickupLatLng = LatLng(pLocs.first.latitude, pLocs.first.longitude);
        _dropOffLatLng = LatLng(dLocs.first.latitude, dLocs.first.longitude);
        _addMarkers();
        if (_googleApiKey.isNotEmpty) _getPolylines();
      } else if(mounted) { setState(() => _errorMessage = 'Could not find coordinates.'); }
    } catch (e) { if(mounted) setState(() => _errorMessage = 'Geocoding error: $e'); }
  }

  void _addMarkers() {
    _markers.clear();
    if (_pickupLatLng != null) _markers.add(Marker(markerId: const MarkerId('pickup'),position: _pickupLatLng!,infoWindow: InfoWindow(title: 'Pickup: ${widget.deliveryDetails['DonatorUsername'] ?? 'N/A'}'),icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),),);
    if (_dropOffLatLng != null) _markers.add(Marker(markerId: const MarkerId('dropoff'),position: _dropOffLatLng!,infoWindow: InfoWindow(title: 'Drop-off: ${widget.deliveryDetails['FoodBankName'] ?? 'User Drop-off'}'),icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),),);
  }

  Future<void> _getPolylines() async {
    if (_pickupLatLng == null || _dropOffLatLng == null || _googleApiKey.isEmpty) return;
    _polylines.clear(); PolylinePoints pPoints = PolylinePoints();
    try {
      PolylineResult res = await pPoints.getRouteBetweenCoordinates(googleApiKey: _googleApiKey, request: PolylineRequest(origin: PointLatLng(_pickupLatLng!.latitude, _pickupLatLng!.longitude), destination: PointLatLng(_dropOffLatLng!.latitude, _dropOffLatLng!.longitude), mode: TravelMode.driving));
      if (res.points.isNotEmpty && mounted) setState(() => _polylines.add(Polyline(polylineId: const PolylineId('route'), color: Colors.blueAccent, width: 6, points: res.points.map((p) => LatLng(p.latitude, p.longitude)).toList())));
    } catch (e) { /* silent catch */ }
  }

  void _onMapCreated(GoogleMapController controller) {
    _mapController = controller;
    if (_pickupLatLng != null && _dropOffLatLng != null) {
      LatLngBounds bounds = LatLngBounds(
        southwest: LatLng(
            _pickupLatLng!.latitude < _dropOffLatLng!.latitude ? _pickupLatLng!.latitude : _dropOffLatLng!.latitude,
            _pickupLatLng!.longitude < _dropOffLatLng!.longitude ? _pickupLatLng!.longitude : _dropOffLatLng!.longitude
        ),
        northeast: LatLng(
            _pickupLatLng!.latitude > _dropOffLatLng!.latitude ? _pickupLatLng!.latitude : _dropOffLatLng!.latitude,
            _pickupLatLng!.longitude > _dropOffLatLng!.longitude ? _pickupLatLng!.longitude : _dropOffLatLng!.longitude
        ),
      );
      _mapController?.animateCamera(CameraUpdate.newLatLngBounds(bounds, 100.0));
    }
  }

  Future<void> _launchMapsUrl(LatLng dest) async {
    final gUrl = 'https://www.google.com/maps/dir/?api=1&destination=${dest.latitude},${dest.longitude}&travelmode=driving';
    if (!await launchUrl(Uri.parse(gUrl), mode: LaunchMode.externalApplication)) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not launch maps.')));
    }
  }

  Future<void> _updateStatus(String newStatus) async {
    if (_isUpdatingStatus || _updateStatusApiUrl.isEmpty) return;
    final rId = await RiderSessionManager.getRiderId();
    if (rId == null) { if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Rider ID not found.'))); return; }
    setState(() => _isUpdatingStatus = true);
    try {
      final response = await http.post(Uri.parse(_updateStatusApiUrl),body: {'match_id':widget.matchId.toString(),'rider_id':rId.toString(),'new_status':newStatus,}).timeout(const Duration(seconds:20));
      if(mounted){
        if(response.statusCode==200){
          final data=json.decode(response.body);
          if(data['success']==true){
            setState(()=>_currentMatchStatus=newStatus);
            if(newStatus=='Delivered')_showCompletionDialog();
          }
        }
      }
    }catch(e){ /* silent catch */ }
    finally { if(mounted)setState(()=>_isUpdatingStatus=false); }
  }

  void _showCompletionDialog() {
    showDialog(context:context,barrierDismissible:false,builder:(ctx)=>AlertDialog(title:const Text('Delivery Completed!'),content:const Text('Thank you for your service.'),actions: [TextButton(child:const Text('OK'),onPressed:(){Navigator.of(ctx).pop();if(Navigator.canPop(context))Navigator.of(context).pop();})]));
  }

  @override
  Widget build(BuildContext context) {
    final delivery = widget.deliveryDetails;
    final donatorImage = _getFullImageUrl(delivery['DonatorProfileImage']?.toString());
    final donatorUserID = delivery['DonatorUserID'];
    final foodBankIDForChat = delivery['FoodBankIDForChat'];

    return Scaffold(
      appBar: AppBar(
        title: Text('Delivery D${delivery['DonationID']}-M${widget.matchId}'),
        backgroundColor: Theme.of(context).primaryColor, foregroundColor: Colors.white,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage.isNotEmpty
          ? Center(child: Padding(padding: const EdgeInsets.all(16.0), child: Text(_errorMessage, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red, fontSize: 16))))
          : Column(
        children: [
          SizedBox(
            height: MediaQuery.of(context).size.height * 0.35,
            child: GoogleMap(onMapCreated: _onMapCreated, initialCameraPosition: CameraPosition(target: _pickupLatLng ?? _dropOffLatLng ?? const LatLng(3.1390,101.6869), zoom: 14.0,), markers: _markers, polylines: _polylines, myLocationButtonEnabled: true, zoomControlsEnabled: true,),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildSectionTitle('Current Status: $_currentMatchStatus'),
                  const SizedBox(height: 10),

                  if (_scheduledPickupTime != null || _scheduledDeliveryTime != null)
                    Card(
                      elevation:2,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(10)),child:Padding(padding:const EdgeInsets.all(12.0),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[_buildSectionTitle('Schedule'),const SizedBox(height:5),if(_scheduledPickupTime!=null) _buildInfoRow(Icons.schedule,'Pickup By:',DateFormat('EEE, hh:mm a').format(_scheduledPickupTime!.toLocal()),Colors.blue),if(_scheduledDeliveryTime!=null) _buildInfoRow(Icons.timer_outlined,'Deliver By:',DateFormat('EEE, hh:mm a').format(_scheduledDeliveryTime!.toLocal()),Colors.cyan)],),),),
                  if (_scheduledPickupTime != null || _scheduledDeliveryTime != null) const SizedBox(height: 16),

                  _buildLocationCard(
                    title: 'Pickup Information', icon: Icons.store_mall_directory, iconColor: Colors.orange,
                    name: delivery['DonatorUsername'] ?? 'N/A', avatarUrl: donatorImage, avatarFallbackIcon: Icons.person,
                    address: delivery['Pickup_Location'] ?? 'N/A', phone: delivery['DonatorPhone']?.toString(),
                    locationLatLng: _pickupLatLng, chatTargetId: donatorUserID, chatTargetType: MessageSenderType.user,
                    matchId: widget.matchId, unreadCount: _unreadFromUser,
                  ),
                  const SizedBox(height: 16),

                  _buildLocationCard(
                    title: 'Drop-off Information', icon: Icons.fastfood_outlined, iconColor: Colors.green,
                    name: delivery['FoodBankName'] ?? 'User Drop-off', avatarFallbackIcon: Icons.business,
                    address: delivery['FoodBankLocation'] ?? delivery['Drop_Off_Location'] ?? 'N/A', phone: delivery['FoodBankPhone']?.toString(),
                    locationLatLng: _dropOffLatLng, chatTargetId: foodBankIDForChat, chatTargetType: MessageSenderType.foodbank,
                    matchId: widget.matchId, unreadCount: _unreadFromFoodbank,
                  ),
                  const SizedBox(height: 16),

                  // *** NEW DETAILED ITEMS CARD ***
                  _buildDeliveryItemsCard(delivery),

                  const SizedBox(height: 20),
                  _buildActionButtons(),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title) { return Text(title,style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold));}
  Widget _buildInfoRow(IconData i, String l, String v, Color c) { return Padding(padding:const EdgeInsets.symmetric(vertical:3.0),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(i,size:18,color:c),const SizedBox(width:10),Text('$l ',style:TextStyle(fontSize:14,fontWeight:FontWeight.w500)),Expanded(child:Text(v,style:TextStyle(fontSize:14,color:Colors.grey[700])))]));}

  // *** NEW WIDGET TO DISPLAY ITEMS ***
  Widget _buildDeliveryItemsCard(Map<String, dynamic> delivery) {
    final List<dynamic> items = delivery['items'] ?? [];
    final String notes = delivery['DonationDescription']?.toString() ?? '';

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSectionTitle('Delivery Contents'),
            const Divider(height: 16),

            if (items.isNotEmpty)
              ...items.map((item) {
                final String itemName = item['ItemName'] ?? 'Unknown Item';
                final String quantity = (item['Quantity'] ?? 0).toString();
                final String? weight = item['Weight_Gram']?.toString();

                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4.0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 4.0),
                        child: Icon(Icons.circle, size: 8, color: Colors.black54),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          itemName,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        "Qty: $quantity ${weight != null ? '(${weight}g each)' : ''}",
                        style: const TextStyle(fontSize: 14, color: Colors.black54),
                      ),
                    ],
                  ),
                );
              }).toList(),

            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8.0),
                child: Text(
                  'Item details are not available for this delivery.',
                  style: TextStyle(fontSize: 14, fontStyle: FontStyle.italic, color: Colors.grey[600]),
                ),
              ),

            if (notes.isNotEmpty) ...[
              const Divider(height: 20),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.notes_outlined, size: 20, color: Colors.grey[700]),
                  const SizedBox(width: 8),
                  const Text("Notes from Donor:", style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                ],
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.only(left: 28.0),
                child: Text(
                  notes,
                  style: TextStyle(fontSize: 14, fontStyle: FontStyle.italic, color: Colors.grey[700]),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildLocationCard({
    required String title, required IconData icon, required Color iconColor, required String name,
    String? avatarUrl, IconData? avatarFallbackIcon, required String address, String? phone,
    LatLng? locationLatLng, dynamic chatTargetId, required MessageSenderType chatTargetType,
    required int matchId, required int unreadCount,
  }) {
    bool canChat = chatTargetId != null && widget.serverBaseUrl.isNotEmpty;
    final deliveryData = widget.deliveryDetails;

    return Card(
      elevation: 2, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [ Icon(icon, color: iconColor, size: 24), const SizedBox(width: 8), Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))]),
            const Divider(height: 15),
            Row(children: [
              CircleAvatar(radius:22,backgroundImage:avatarUrl!=null&&avatarUrl.isNotEmpty?NetworkImage(avatarUrl):null,child:(avatarUrl==null||avatarUrl.isEmpty)?Icon(avatarFallbackIcon??Icons.location_city,size:22):null),
              const SizedBox(width:10),Expanded(child:Text(name,style:const TextStyle(fontSize:15,fontWeight:FontWeight.w500)))]),
            const SizedBox(height: 8),
            Text(address, style: TextStyle(fontSize: 14, color: Colors.grey[700])),

            if ((phone != null && phone.isNotEmpty) || canChat || locationLatLng != null)
              Padding(
                padding: const EdgeInsets.only(top: 8.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (phone != null && phone.isNotEmpty) TextButton.icon(icon:Icon(Icons.call,size:18),label:const Text("Call"),onPressed:()async{final Uri u=Uri(scheme:'tel',path:phone); if(await canLaunchUrl(u))await launchUrl(u);}),
                    if (canChat) TextButton.icon(
                      icon: Stack(clipBehavior: Clip.none, children: [Icon(Icons.chat_bubble_outline, size: 18), if (unreadCount > 0) Positioned(right: -5, top: -5, child: Container(padding: const EdgeInsets.all(1.5), decoration: BoxDecoration(color: Colors.red, borderRadius: BorderRadius.circular(7)), constraints: const BoxConstraints(minWidth: 14, minHeight: 14), child: Text('$unreadCount', style: const TextStyle(color: Colors.white, fontSize: 9), textAlign: TextAlign.center),),),],),
                      label: const Text("Chat"),
                      onPressed: () async {
                        if (_currentRiderId == null) return;
                        int? targetIdInt = int.tryParse(chatTargetId.toString());
                        if (targetIdInt == null) return;
                        String targetDisplayName = (chatTargetType == MessageSenderType.user ? (deliveryData['DonatorUsername'] ?? 'Donator') : (deliveryData['FoodBankName'] ?? 'Recipient'));
                        if (chatTargetType == MessageSenderType.user) { if (mounted && _unreadFromUser > 0) setState(() => _unreadFromUser = 0); }
                        else if (chatTargetType == MessageSenderType.foodbank) { if (mounted && _unreadFromFoodbank > 0) setState(() => _unreadFromFoodbank = 0); }
                        if (!mounted) return;
                        Navigator.push(context, MaterialPageRoute(builder: (context) => ChatScreen(matchId: matchId, currentUserId: _currentRiderId!, currentUserType: MessageSenderType.rider, otherPartyId: targetIdInt, otherPartyType: chatTargetType, chatTitle: 'Chat with $targetDisplayName', baseAppUrl: widget.serverBaseUrl,
                        ),)).then((_) { if(mounted && _currentRiderId != null) _fetchSpecificUnreadCounts(); });
                      },
                    ),
                    if (locationLatLng != null) ElevatedButton.icon(icon:const Icon(Icons.directions_outlined,size:18),label:const Text('Navigate'),onPressed:()=>_launchMapsUrl(locationLatLng),style:ElevatedButton.styleFrom(padding:const EdgeInsets.symmetric(horizontal:12,vertical:8),textStyle:const TextStyle(fontSize:13))),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionButtons() {
    if(_isUpdatingStatus)return const Center(child:CircularProgressIndicator());
    if(_currentMatchStatus=='Accepted')return SizedBox(width:double.infinity,child:ElevatedButton.icon(icon:const Icon(Icons.local_shipping_outlined,color:Colors.white),label:const Text('Mark as Picked Up',style:TextStyle(color:Colors.white,fontSize:16)),onPressed:()=>_updateStatus('PickedUp'),style:ElevatedButton.styleFrom(backgroundColor:Colors.orange[700],padding:const EdgeInsets.symmetric(vertical:14))));
    else if(_currentMatchStatus=='PickedUp')return SizedBox(width:double.infinity,child:ElevatedButton.icon(icon:const Icon(Icons.check_circle_outline,color:Colors.white),label:const Text('Mark as Delivered',style:TextStyle(color:Colors.white,fontSize:16)),onPressed:()=>_updateStatus('Delivered'),style:ElevatedButton.styleFrom(backgroundColor:Colors.green[700],padding:const EdgeInsets.symmetric(vertical:14))));
    else if(_currentMatchStatus=='Delivered')return Center(child:Column(children:[Icon(Icons.check_circle,color:Colors.green[700],size:48),const SizedBox(height:8),const Text('Delivery Completed!',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),const SizedBox(height:10),ElevatedButton(child:const Text('Back to Deliveries'),onPressed:(){if(Navigator.canPop(context))Navigator.of(context).pop();})]));
    return const SizedBox.shrink();
  }
}