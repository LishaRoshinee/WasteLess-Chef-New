import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart' as geo;
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:math' show asin, cos, sqrt, sin, pi; // For distance calculation
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:url_launcher/url_launcher.dart';
import 'bottom_bar.dart';
import 'home.dart';
import 'order.dart';
import 'session_manager.dart';

class DonationPage extends StatefulWidget {
  @override
  _DonationPageState createState() => _DonationPageState();
}

class _DonationPageState extends State<DonationPage> {
  TextEditingController _locationController = TextEditingController();
  List<dynamic> _foodBanks = [];
  bool _isLoadingFoodBanks = true;
  bool _isProcessingLocation = false;
  String _baseApiUrl = '';
  String _baseImageUrl = '';
  FocusNode _locationFocusNode = FocusNode();

  String? _lastFetchedCity;
  String? _lastFetchedState;
  String? _lastFetchedSearchTerm;

  // User's current geocoded location details
  double? _currentUserLatitude;
  double? _currentUserLongitude;
  String? _currentUserState;

  @override
  void initState() {
    super.initState();
    _loadApiConfig().then((_) {
      if (_baseApiUrl.isNotEmpty) {
        _initializeLocationAndFetchBanks();
      } else {
        if (mounted) setState(() { _isLoadingFoodBanks = false; _isProcessingLocation = false; });
      }
    });
    _locationFocusNode.addListener(_onLocationFocusChange);
  }

  @override
  void dispose() {
    _locationFocusNode.removeListener(_onLocationFocusChange);
    _locationFocusNode.dispose();
    _locationController.dispose();
    super.dispose();
  }

  void _onLocationFocusChange() {
    if (!_locationFocusNode.hasFocus && !_isProcessingLocation) {
      print("Location TextField lost focus. Current text: '${_locationController.text}'");
      final String currentText = _locationController.text.trim();
      if (currentText.isNotEmpty) {
        // If text field has content, geocode it and fetch
        _handleManualLocationEditAndFetchBanks();
      } else {
        // If field is empty, fetch for current user's state (if known) or last known state,
        // without specific city or search term derived from the (now empty) text field.
        // _currentUserState might have been set by GPS or previous DB load.
        print("Location field empty on focus lost. Fetching for state: ${_currentUserState ?? _lastFetchedState}");
        _fetchFoodBanks(
            cityQuery: null,
            stateQuery: _currentUserState ?? _lastFetchedState,
            searchTerm: null // Explicitly no search term if field is empty
        );
      }
    }
  }

  Future<void> _loadApiConfig() async {
    await dotenv.load(fileName: ".env");
    String? env = dotenv.env['ENVIRONMENT'];
    String? serverIp = env == 'dev' ? dotenv.env['DB_HOST_EMU'] : dotenv.env['DB_HOST_IP'];

    if (serverIp == null || serverIp.isEmpty) {
      print('Error: Server IP for API is not configured.');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Server configuration error.')));
        setState(() { _baseApiUrl = ''; _isLoadingFoodBanks = false; _isProcessingLocation = false; });
      }
      return;
    }
    if (mounted) {
      _baseApiUrl = 'http://$serverIp/waste_less_chef/donation_api.php';
      _baseImageUrl = 'http://$serverIp/waste_less_chef/';
      print('DEBUG: Constructed _baseApiUrl: $_baseApiUrl');
      print('DEBUG: Constructed _baseImageUrl: $_baseImageUrl');
    }
  }

  Future<Map<String, String>> _getAuthHeaders() async {
    String? authToken = SessionManager.authToken;
    if (authToken == null) {
      print("Auth token is null. Cannot create auth headers for authenticated requests.");
      return {};
    }
    // IMPORTANT: Ensure authToken is the numeric UserID as a string for your PHP's simplified auth
    print("Auth token available: $authToken. Type: ${authToken.runtimeType}");
    if (int.tryParse(authToken) == null && authToken.isNotEmpty) {
      print("WARNING: Auth token '$authToken' is not purely numeric. PHP simplified auth might fail.");
    }
    return {'Authorization': 'Bearer $authToken'};
  }

  Future<void> _initializeLocationAndFetchBanks() async {
    await _initializeLocation();
    await _fetchFoodBanksBasedOnControllerLocation(isInitialLoad: true);
  }

  Future<void> _initializeLocation() async {
    if (_baseApiUrl.isEmpty) {
      if (mounted) setState(() => _isProcessingLocation = false);
      return;
    }
    if (mounted) setState(() => _isProcessingLocation = true);
    bool locationSet = false;

    if (SessionManager.isLoggedIn()) {
      print("User is logged in. Attempting to fetch location from DB.");
      try {
        final Uri uri = Uri.parse('$_baseApiUrl?action=get_user_location');
        final headers = await _getAuthHeaders();
        if (headers.isNotEmpty) {
          final userResponse = await http.get(uri, headers: headers);
          if (userResponse.statusCode == 200) {
            final responseData = json.decode(userResponse.body);
            if (responseData['location'] != null && responseData['location'].toString().isNotEmpty) {
              String dbLocation = responseData['location'];
              print("Fetched location from DB: $dbLocation");
              if (mounted) _locationController.text = dbLocation;
              locationSet = true;
              await _geocodeAndSetCurrentUserLocation(dbLocation, isSilent: true);
            } else {
              print("DB location is null or empty.");
            }
          } else {
            print('Failed to fetch user location from DB (Status: ${userResponse.statusCode}) Body: ${userResponse.body}');
            // Don't clear session here, let other parts handle global auth issues if any
          }
        } else {
          print('Could not fetch user location from DB: Auth token not available or invalid for header construction.');
        }
      } catch (e) {
        print('Error fetching user location from DB: $e.');
      }
    } else {
      print("User not logged in. Skipping DB location fetch.");
    }

    if (!locationSet) {
      print("Location not set from DB or user not logged in. Attempting GPS.");
      await _getCurrentLocation(saveToDb: false);
    }
    if (mounted) setState(() => _isProcessingLocation = false);
  }

  Future<void> _geocodeAndSetCurrentUserLocation(String address, {bool isSilent = false}) async {
    if (address.trim().isEmpty) return;
    if (!isSilent && mounted) setState(() => _isProcessingLocation = true);
    try {
      print("Geocoding for lat/lon/state: '$address'");
      List<geo.Location> locations = await geo.locationFromAddress(address).timeout(const Duration(seconds: 7));
      if (locations.isNotEmpty) {
        geo.Location firstLoc = locations.first;
        List<geo.Placemark> placemarks = await geo.placemarkFromCoordinates(firstLoc.latitude, firstLoc.longitude).timeout(const Duration(seconds: 7));
        if (placemarks.isNotEmpty) {
          if (mounted) {
            _currentUserLatitude = firstLoc.latitude;
            _currentUserLongitude = firstLoc.longitude;
            _currentUserState = placemarks.first.administrativeArea;
            print("Geocoded '$address' to State: $_currentUserState, Lat: $_currentUserLatitude, Lon: $_currentUserLongitude");
          }
        } else {
          print("Placemarks not found for '$address' at ${firstLoc.latitude},${firstLoc.longitude}");
        }
      } else {
        print("Locations not found for address '$address'");
      }
    } catch (e) {
      print("Error during geocoding of '$address': $e");
      if (mounted) {
        _currentUserLatitude = null;
        _currentUserLongitude = null;
        _currentUserState = null; // Clear if geocoding fails
      }
    } finally {
      if (!isSilent && mounted) setState(() => _isProcessingLocation = false);
    }
  }


  Future<void> _getCurrentLocationAndUpdateTextFieldAndFetchBanks({bool saveToDb = true}) async {
    if (mounted) setState(() => _isProcessingLocation = true);
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Please enable location services.'))); return; }
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Location permission denied.'))); return; }
      }
      if (permission == LocationPermission.deniedForever) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Location permission permanently denied.'))); return; }

      Position position = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);
      List<geo.Placemark> placemarks = await geo.placemarkFromCoordinates(position.latitude, position.longitude);

      if (placemarks.isNotEmpty) {
        geo.Placemark place = placemarks.first;
        String address = _formatPlacemark(place);
        if (mounted) {
          _locationController.text = address;
          _currentUserLatitude = position.latitude;
          _currentUserLongitude = position.longitude;
          _currentUserState = place.administrativeArea;
          print("GPS Location: Lat: $_currentUserLatitude, Lon: $_currentUserLongitude, State: $_currentUserState, Address: $address");
        }
        if (saveToDb && SessionManager.isLoggedIn()) {
          if (_baseApiUrl.isNotEmpty) {
            print("Attempting to save GPS location to DB.");
            await _saveLocationToDatabase(address);
          } else {
            print("Cannot save GPS location to DB: _baseApiUrl not initialized.");
          }
        }
        await _fetchFoodBanksBasedOnControllerLocation();
      } else {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not determine address from GPS.')));
      }
    } catch (e) {
      print('Error getting GPS location: $e');
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error getting GPS location.')));
    } finally {
      if (mounted) setState(() => _isProcessingLocation = false);
    }
  }

  Future<void> _getCurrentLocation({bool saveToDb = true}) async {
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) { print("_getCurrentLocation (silent): Location services disabled."); return; }
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission(); // Request if denied
        if (permission == LocationPermission.denied) { print("_getCurrentLocation (silent): Location permission denied."); return; }
      }
      if (permission == LocationPermission.deniedForever) { print("_getCurrentLocation (silent): Location permission permanently denied."); return; }


      Position position = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);
      List<geo.Placemark> placemarks = await geo.placemarkFromCoordinates(position.latitude, position.longitude);
      if (placemarks.isNotEmpty) {
        geo.Placemark place = placemarks.first;
        String address = _formatPlacemark(place);
        if (mounted) {
          _locationController.text = address;
          _currentUserLatitude = position.latitude;
          _currentUserLongitude = position.longitude;
          _currentUserState = place.administrativeArea;
          print("Initial GPS (silent): State: $_currentUserState, Lat: $_currentUserLatitude, Lon: $_currentUserLongitude, Address: $address");
        }
        if (saveToDb && SessionManager.isLoggedIn() && _baseApiUrl.isNotEmpty) {
          print("Attempting to save initial GPS location to DB (silent).");
          await _saveLocationToDatabase(address);
        }
      } else {
        print("_getCurrentLocation (silent): Could not get placemarks from GPS.");
      }
    } catch (e) {
      print('Error in _getCurrentLocation (silent for init): $e');
    }
  }

  String _formatPlacemark(geo.Placemark place){
    String street = place.street ?? '';
    String locality = place.locality ?? '';
    String administrativeArea = place.administrativeArea ?? '';
    String postalCode = place.postalCode ?? '';
    String thoroughfare = place.thoroughfare ?? ''; // Often same as street or more general
    String subLocality = place.subLocality ?? ''; // More specific part of a locality

    List<String> addressParts = [];

    // Prefer street if available and specific enough
    if (street.isNotEmpty && !street.toLowerCase().contains(thoroughfare.toLowerCase()) && !street.toLowerCase().contains(subLocality.toLowerCase())) {
      addressParts.add(street);
    } else if (thoroughfare.isNotEmpty && !thoroughfare.toLowerCase().contains(subLocality.toLowerCase())) {
      addressParts.add(thoroughfare);
    }

    if (subLocality.isNotEmpty && subLocality.toLowerCase() != locality.toLowerCase()) {
      if (!addressParts.any((part) => part.toLowerCase().contains(subLocality.toLowerCase()))) {
        addressParts.add(subLocality);
      }
    }
    if (locality.isNotEmpty) {
      if (!addressParts.any((part) => part.toLowerCase().contains(locality.toLowerCase()))) {
        addressParts.add(locality);
      }
    }
    if (administrativeArea.isNotEmpty) addressParts.add(administrativeArea);
    if (postalCode.isNotEmpty) addressParts.add(postalCode);

    // Join distinct parts
    String address = addressParts.toSet().toList().where((s) => s.isNotEmpty).join(', ');
    return address.isEmpty ? "Address not found" : address;
  }

  Future<void> _saveLocationToDatabase(String address) async {
    if (_baseApiUrl.isEmpty || address.trim().isEmpty) return;
    if (!SessionManager.isLoggedIn()){
      print("Cannot save location to DB: User not logged in.");
      return;
    }

    try {
      final headers = await _getAuthHeaders();
      if (headers.isEmpty) {
        print('Cannot save location to DB: Auth token not available or invalid for header construction.');
        return;
      }
      print("Saving location to DB: $address with headers: $headers");
      final response = await http.post(
        Uri.parse(_baseApiUrl),
        headers: {
          ...headers,
          'Content-Type': 'application/x-www-form-urlencoded'
        },
        body: {'action': 'update_user_location', 'location': address},
      );
      if (response.statusCode == 200) {
        final responseData = json.decode(response.body);
        print('Save location response: ${responseData["message"]}');
      } else {
        print('Failed to save location to DB. Status: ${response.statusCode}. Body: ${response.body}');
      }
    } catch (e) {
      print('Error saving location to database: $e');
    }
  }

  double _calculateDistanceInKm(double lat1, double lon1, double lat2, double lon2) {
    const R = 6371;
    var dLat = (lat2 - lat1) * (pi / 180);
    var dLon = (lon2 - lon1) * (pi / 180);
    var a = sin(dLat / 2) * sin(dLat / 2) +
        cos(lat1 * (pi / 180)) * cos(lat2 * (pi / 180)) *
            sin(dLon / 2) * sin(dLon / 2);
    var c = 2 * asin(sqrt(a));
    var d = R * c;
    return d;
  }

  Future<void> _fetchFoodBanks({String? cityQuery, String? stateQuery, String? searchTerm}) async {
    if (_baseApiUrl.isEmpty) {
      if (mounted) setState(() => _isLoadingFoodBanks = false);
      return;
    }
    if (mounted) setState(() => _isLoadingFoodBanks = true);

    String? effectiveStateQuery = stateQuery ?? _currentUserState ?? _lastFetchedState;

    try {
      String url = '$_baseApiUrl?action=get_foodbanks';

      if (cityQuery != null && cityQuery.isNotEmpty) {
        url += '&city=${Uri.encodeComponent(cityQuery)}';
      }
      if (effectiveStateQuery != null && effectiveStateQuery.isNotEmpty) {
        url += '&state=${Uri.encodeComponent(effectiveStateQuery)}';
        print("Fetching food banks FOR STATE: $effectiveStateQuery");
      } else {
        print("Fetching food banks without specific state filter. (User's current state: $_currentUserState, Last fetched state: $_lastFetchedState)");
      }
      if (searchTerm != null && searchTerm.isNotEmpty) {
        url += '&searchTerm=${Uri.encodeComponent(searchTerm)}';
        print("Using search term: $searchTerm");
      } else {
        print("No specific search term provided to API.");
      }
      print("Fetching food banks with URL: $url");

      // Update last fetched criteria *before* the call
      // so if it fails, we don't re-fetch with same failing criteria if not changed by user
      _lastFetchedCity = cityQuery;
      _lastFetchedState = effectiveStateQuery;
      _lastFetchedSearchTerm = searchTerm;

      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200) {
        List<dynamic> rawFoodBanks = json.decode(response.body);
        List<dynamic> processedFoodBanks = [];

        for (var bankData in rawFoodBanks) {
          if (bankData is Map<String, dynamic>) {
            Map<String, dynamic> bank = Map<String, dynamic>.from(bankData);

            dynamic latRaw = bank['Latitude'];
            dynamic lonRaw = bank['Longitude'];

            double? bankLat = (latRaw is num) ? latRaw.toDouble() : ( (latRaw is String) ? double.tryParse(latRaw) : null );
            double? bankLon = (lonRaw is num) ? lonRaw.toDouble() : ( (lonRaw is String) ? double.tryParse(lonRaw) : null );

            bank['parsedLatitude'] = bankLat;
            bank['parsedLongitude'] = bankLon;

            if (_currentUserLatitude != null && _currentUserLongitude != null &&
                bankLat != null && bankLon != null) {
              bank['distanceKm'] = _calculateDistanceInKm(
                  _currentUserLatitude!, _currentUserLongitude!,
                  bankLat, bankLon
              );
            } else {
              bank['distanceKm'] = null;
            }
            processedFoodBanks.add(bank);
          }
        }

        processedFoodBanks.sort((a, b) {
          double? distA = a['distanceKm'];
          double? distB = b['distanceKm'];
          if (distA == null && distB == null) return 0;
          if (distA == null) return 1;
          if (distB == null) return -1;
          return distA.compareTo(distB);
        });

        if (mounted) setState(() => _foodBanks = processedFoodBanks);
      } else {
        print('Failed to load food banks. Status: ${response.statusCode}. Body: ${response.body}');
        if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed to load food banks. Status: ${response.statusCode}')));
        if (mounted) setState(() => _foodBanks = []); // Clear food banks on failure
      }
    } catch (e) {
      print('Error fetching food banks: $e');
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error fetching food banks: $e')));
      if (mounted) setState(() => _foodBanks = []); // Clear food banks on error
    } finally {
      if (mounted) setState(() => _isLoadingFoodBanks = false);
    }
  }

  Future<void> _fetchFoodBanksBasedOnControllerLocation({bool isInitialLoad = false}) async {
    final String rawSearchTerm = _locationController.text.trim();

    if (rawSearchTerm.isEmpty) {
      print("Controller empty. Fetching with current user state ('$_currentUserState') or last known filter.");
      await _fetchFoodBanks(
          cityQuery: null,
          stateQuery: _currentUserState ?? _lastFetchedState,
          searchTerm: null // No specific search term if field is empty
      );
      return;
    }

    String? geocodedCity;
    String? geocodedState;
    double? geocodedLat;
    double? geocodedLon;

    if (mounted) setState(() => _isProcessingLocation = true);
    try {
      print("Geocoding address from text field: '$rawSearchTerm'");
      List<geo.Location> locations = await geo.locationFromAddress(rawSearchTerm).timeout(const Duration(seconds: 7));
      if (locations.isNotEmpty) {
        geo.Location firstLocation = locations.first;
        geocodedLat = firstLocation.latitude;
        geocodedLon = firstLocation.longitude;

        List<geo.Placemark> placemarks = await geo.placemarkFromCoordinates(firstLocation.latitude, firstLocation.longitude).timeout(const Duration(seconds:7));
        if (placemarks.isNotEmpty) {
          geo.Placemark place = placemarks.first;
          geocodedCity = place.locality;
          geocodedState = place.administrativeArea;
          print("Text field geocoded to: City: '$geocodedCity', State: '$geocodedState', Lat: $geocodedLat, Lon: $geocodedLon");
        }
      }
    } catch (e) {
      print("Exception during geocoding '$rawSearchTerm': $e. Will use raw search term for API if city/state not found.");
      // Keep geocodedLat/Lon if available, even if city/state parts failed
    } finally {
      if (mounted) setState(() => _isProcessingLocation = false);
    }

    // Update _currentUser... fields based on the text field's geocoding result
    if (geocodedLat != null) _currentUserLatitude = geocodedLat;
    if (geocodedLon != null) _currentUserLongitude = geocodedLon;
    if (geocodedState != null) _currentUserState = geocodedState; // This state will be used for API query

    // Determine if API query parameters truly changed
    bool cityCritChanged = geocodedCity != _lastFetchedCity;
    bool stateCritChanged = _currentUserState != _lastFetchedState; // Compare with actual last fetched state

    // *** MODIFIED LOGIC FOR searchTerm ***
    // If we successfully geocoded to a city and state, we rely on that for geographic filtering.
    // The rawSearchTerm (full address) is too specific for the API's LIKE clauses on Foodbank.Location.
    // So, if city and state are found, we send `null` as searchTerm to the API.
    // If city/state are NOT found from geocoding, then we send rawSearchTerm to API for broader matching.
    String? apiSearchTerm;
    if (geocodedCity != null && geocodedCity.isNotEmpty && _currentUserState != null && _currentUserState!.isNotEmpty) {
      apiSearchTerm = null; // Rely on city/state for geo-filter; client sorts by distance.
      print("Using geocoded city/state for API filter, searchTerm will be null for API.");
    } else {
      apiSearchTerm = rawSearchTerm; // Fallback to raw search term if geocoding is incomplete
      print("Geocoding for city/state incomplete, using raw text as searchTerm for API: '$apiSearchTerm'");
    }
    bool searchTermCritChanged = apiSearchTerm != _lastFetchedSearchTerm;
    // *************************************

    bool criteriaChanged = cityCritChanged || stateCritChanged || searchTermCritChanged;

    if (criteriaChanged || isInitialLoad || _foodBanks.isEmpty) {
      print("Fetching food banks. Criteria changed: $criteriaChanged (CityCrit: $cityCritChanged, StateCrit: $stateCritChanged, TermCrit: $searchTermCritChanged), Initial Load: $isInitialLoad, FoodBanks empty: ${_foodBanks.isEmpty}");
      _fetchFoodBanks(
          cityQuery: geocodedCity,
          stateQuery: _currentUserState,
          searchTerm: apiSearchTerm
      );
    } else {
      print("Filter criteria (geocoded city/state + derived API search term) are the same as last fetch. Skipping API call.");
    }
  }

  Future<void> _handleManualLocationEditAndFetchBanks() async {
    final String fullAddressQuery = _locationController.text.trim();
    if (_isProcessingLocation) {
      print("Manual edit handling skipped: another location process is active.");
      return;
    }

    if (fullAddressQuery.isNotEmpty) {
      if (SessionManager.isLoggedIn() && _baseApiUrl.isNotEmpty) {
        print("Attempting to save manually edited location to DB: $fullAddressQuery");
        await _saveLocationToDatabase(fullAddressQuery);
      }
      await _fetchFoodBanksBasedOnControllerLocation();
    } else {
      // Text field cleared by user.
      print("Location field cleared by user. Fetching based on current user's state ('$_currentUserState') or last filter.");
      _currentUserLatitude = null; // No specific lat/lon if field is empty for current search
      _currentUserLongitude = null;
      // _currentUserState would retain value from GPS/DB if previously set, which is good for fallback
      _fetchFoodBanks(cityQuery: null, stateQuery: _currentUserState ?? _lastFetchedState, searchTerm: null);
    }
  }

  Future<void> _launchMapsUrl(String address) async {
    final String googleMapsUrl = "https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(address)}";
    final Uri uri = Uri.parse(googleMapsUrl);

    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        print('Could not launch $uri');
        if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not open maps for: $address')));
      }
    } catch(e) {
      print('Error launching maps: $e');
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error opening maps.')));
    }
  }


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: const Color(0xFF5A8F7B),
        title: const Text('FOOD DONATION', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(builder: (context) => HomeScreen()),
            );
          },
        ),
      ),
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("Your Location:", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              SizedBox(height: 8),
              TextField(
                controller: _locationController,
                focusNode: _locationFocusNode,
                decoration: InputDecoration(
                  prefixIcon: Icon(Icons.location_on, color: Colors.grey),
                  suffixIcon: _isProcessingLocation
                      ? Padding(padding: const EdgeInsets.all(12.0), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.0)))
                      : IconButton(
                    icon: Icon(Icons.my_location, color: Colors.green),
                    tooltip: 'Get Current GPS Location',
                    onPressed: () => _getCurrentLocationAndUpdateTextFieldAndFetchBanks(saveToDb: true),
                  ),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  contentPadding: EdgeInsets.symmetric(vertical: 10.0, horizontal: 10.0),
                  hintText: "Enter Address, City, State, or Food Bank Name",
                ),
                onSubmitted: _isProcessingLocation ? null : (_) => _handleManualLocationEditAndFetchBanks(),
                readOnly: _isProcessingLocation,
              ),
              SizedBox(height: 20),
              Text("Food Banks Nearby (Sorted by distance):", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              SizedBox(height: 8),
              _isLoadingFoodBanks
                  ? Center(child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: CircularProgressIndicator(),
              ))
                  : _foodBanks.isEmpty
                  ? Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20.0, horizontal: 8.0),
                  child: Text(
                    _baseApiUrl.isEmpty
                        ? 'Server configuration error. Cannot fetch food banks.'
                        : (_lastFetchedState == null && _currentUserState == null && _locationController.text.trim().isEmpty)
                        ? 'Please set your location or search to find nearby food banks.'
                        : 'No food banks found matching your criteria in ${_lastFetchedState ?? _currentUserState ?? 'the searched area'}. Try a broader search if needed.',
                    style: TextStyle(fontSize: 16), textAlign: TextAlign.center,
                  ),
                ),
              )
                  : ListView.builder(
                shrinkWrap: true,
                physics: NeverScrollableScrollPhysics(),
                itemCount: _foodBanks.length,
                itemBuilder: (context, index) {
                  final foodBank = _foodBanks[index];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 16.0),
                    child: InkWell(
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => OrderPage(
                              foodBank: foodBank,
                              pickupAddress: _locationController.text,
                            ),
                          ),
                        );
                      },
                      child: _buildOrganizationCard(
                        foodBank['Name'] ?? 'N/A',
                        foodBank['Location'] ?? 'N/A',
                        foodBank['Phone'] ?? 'N/A',
                        foodBank['OperatingHours'] ?? 'N/A',
                        foodBank['FoodbankImage'] as String?,
                        distanceKm: foodBank['distanceKm'] as double?,
                      ),
                    ),
                  );
                },
              ),
              SizedBox(height: 30),
            ],
          ),
        ),
      ),
      bottomNavigationBar: BottomBar(selectedIndex: 3),
    );
  }

  Widget _buildOrganizationCard(String name, String address, String phone, String hours, String? relativeImagePath, {double? distanceKm}) {
    String? fullImageUrl;
    if (_baseImageUrl.isNotEmpty && relativeImagePath != null && relativeImagePath.isNotEmpty) {
      if(_baseImageUrl.endsWith('/') && relativeImagePath.startsWith('/')){
        fullImageUrl = _baseImageUrl + relativeImagePath.substring(1);
      } else if(!_baseImageUrl.endsWith('/') && !relativeImagePath.startsWith('/')) {
        fullImageUrl = '$_baseImageUrl/$relativeImagePath';
      }
      else {
        fullImageUrl = _baseImageUrl + relativeImagePath;
      }
    }

    return Card(
      clipBehavior: Clip.antiAlias,
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (fullImageUrl != null)
            Image.network(
              fullImageUrl,
              height: 180,
              width: double.infinity,
              fit: BoxFit.cover,
              loadingBuilder: (context, child, loadingProgress) {
                if (loadingProgress == null) return child;
                return Container(
                  height: 180,
                  width: double.infinity,
                  color: Colors.grey[200],
                  child: Center(
                    child: CircularProgressIndicator(
                      value: loadingProgress.expectedTotalBytes != null
                          ? loadingProgress.cumulativeBytesLoaded / loadingProgress.expectedTotalBytes!
                          : null,
                    ),
                  ),
                );
              },
              errorBuilder: (context, error, stackTrace) {
                print("Error loading image $fullImageUrl: $error");
                return Container(
                  height: 180,
                  width: double.infinity,
                  color: Colors.grey[200],
                  child: Icon(Icons.broken_image, color: Colors.grey[400], size: 50),
                );
              },
            )
          else
            Container(
              height: (_baseImageUrl.isNotEmpty && (relativeImagePath == null || relativeImagePath.isEmpty)) ? 50 : 0,
              width: double.infinity,
              color: Colors.grey[100],
              child: (_baseImageUrl.isNotEmpty && (relativeImagePath == null || relativeImagePath.isEmpty))
                  ? Icon(Icons.business, color: Colors.grey[300], size: 30)
                  : null,
            ),

          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        name,
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.green),
                      ),
                    ),
                    if (distanceKm != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 8.0),
                        child: Text(
                          "${distanceKm.toStringAsFixed(1)} km",
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: Colors.blueGrey[700]),
                        ),
                      ),
                  ],
                ),
                SizedBox(height: 8),
                if (address.isNotEmpty && address != 'N/A') _buildCardRow(Icons.location_on, address),
                if (phone.isNotEmpty && phone != 'N/A') _buildCardRow(Icons.phone, phone),
                if (hours.isNotEmpty && hours != 'N/A') _buildCardRow(Icons.access_time, hours),
                if (address.isNotEmpty && address != 'N/A')
                  Padding(
                    padding: const EdgeInsets.only(top: 12.0),
                    child: ElevatedButton.icon(
                      onPressed: () => _launchMapsUrl(address),
                      icon: Icon(Icons.directions, size: 18),
                      label: Text("Get Directions"),
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Color(0xFF5A8F7B),
                          foregroundColor: Colors.white,
                          textStyle: TextStyle(fontSize: 14),
                          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          )
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCardRow(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: Colors.grey),
          SizedBox(width: 8),
          Expanded(child: Text(text, style: TextStyle(fontSize: 14, color: Colors.grey[700]))),
        ],
      ),
    );
  }
}