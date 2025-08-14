import 'package:another_flushbar/flushbar.dart';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:google_ml_kit/google_ml_kit.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:waste_less_chef/session_manager.dart';
import 'dart:convert';
import 'dart:io';
import 'bottom_bar.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:mobile_scanner/mobile_scanner.dart' as mobile_scanner;
import 'package:path_provider/path_provider.dart';

class ExpiryItem {
  String expiryDate;
  String quantity;
  ExpiryItem({required this.expiryDate, required this.quantity});
}

class GS1Data {
  String? gtin;
  DateTime? expiryDate;
  String? batchNumber;
  GS1Data({this.gtin, this.expiryDate, this.batchNumber});
  bool get hasData => gtin != null || expiryDate != null || batchNumber != null;
}

class GS1Parser {
  static const FNC1 = '\u001d';
  GS1Data parse(String rawData) {
    print("Attempting to parse GS1 data: $rawData");
    final data = GS1Data();
    String scannableData = rawData.replaceAll(FNC1, '|');
    int currentIndex = 0;
    while (currentIndex < scannableData.length) {
      if (scannableData.startsWith('01', currentIndex)) {
        currentIndex += 2; int end = currentIndex + 14;
        if (end <= scannableData.length) { data.gtin = scannableData.substring(currentIndex, end); currentIndex = end; continue; }
      } else if (scannableData.startsWith('17', currentIndex)) {
        currentIndex += 2; int end = currentIndex + 6;
        if (end <= scannableData.length) { String dateStr = scannableData.substring(currentIndex, end); try { data.expiryDate = DateFormat('yyMMdd').parseStrict(dateStr); } catch (e) { print("Failed to parse date from AI 17: $dateStr"); } currentIndex = end; continue; }
      } else if (scannableData.startsWith('10', currentIndex)) {
        currentIndex += 2; int separatorIndex = scannableData.indexOf('|', currentIndex); int endIndex = (separatorIndex == -1) ? scannableData.length : separatorIndex; data.batchNumber = scannableData.substring(currentIndex, endIndex); currentIndex = endIndex; if(separatorIndex != -1) currentIndex++; continue;
      } else { break; }
    }
    if(data.gtin == null){ if (rawData.length >= 12 && rawData.length <= 14){ print("No GS1 AI found. Treating as standard barcode."); } return GS1Data(); }
    return data;
  }
}

class DateParsingRule {
  final RegExp regex; final String format; final int priority; final bool isMonthYearOnly;
  DateParsingRule({ required this.regex, required this.format, this.priority = 1, this.isMonthYearOnly = false });
}
class DateCandidate { final DateTime date; final int score; DateCandidate({required this.date, required this.score}); }

class ScanProductScreen extends StatefulWidget {
  @override
  _ScanProductScreenState createState() => _ScanProductScreenState();
}

class _ScanProductScreenState extends State<ScanProductScreen> {
  CameraController? _cameraController;
  bool isCameraInitialized = false;
  bool isProcessing = false;
  XFile? imageFile;
  TextEditingController nameController = TextEditingController();
  TextEditingController priceController = TextEditingController();
  TextEditingController storageController = TextEditingController();
  TextEditingController categoryController = TextEditingController();
  TextEditingController scannedDateController = TextEditingController();
  TextEditingController expiryQuantityController = TextEditingController(text: "1");
  TextEditingController weightController = TextEditingController();
  final TextEditingController _totalWeightController = TextEditingController();
  String? _selectedMeasurementType = 'Packaged';
  final List<String> _measurementOptions = ['Countable', 'Packaged'];
  String _selectedWeightUnit = 'g';
  final List<String> _weightUnitOptions = ['g', 'kg', 'ml', 'l'];
  List<ExpiryItem> expiryItems = [];

  @override
  void initState() {
    super.initState();
    initializeCamera();
    _totalWeightController.addListener(_calculateWeightPerUnit);
    expiryQuantityController.addListener(_recalculateWeightPerUnitOnQuantityChange);
  }

  // =========================================================================
  // === ORCHESTRATOR AND STATE MANAGEMENT FIX ===============================
  // =========================================================================

  /// Clears the form for a new scan. This is a synchronous operation on the state.
  void _resetFormForNewScan() {
    setState(() {
      isProcessing = true;
      imageFile = null;
      nameController.clear();
      weightController.clear();
      _totalWeightController.clear();
      scannedDateController.clear();
      priceController.clear();
    });
  }

  /// Main orchestrator function for scanning any barcode.
  Future<void> _scanBarcodeAndFetchInfo() async {
    if (_cameraController != null) {
      await _cameraController!.dispose();
      if (mounted) setState(() { _cameraController = null; isCameraInitialized = false; });
    }

    final String? rawBarcodeValue = await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const ScannerScreen()),
    );

    await initializeCamera();

    if (rawBarcodeValue == null || !mounted) return;

    // 1. Reset the UI state immediately and visibly.
    _resetFormForNewScan();
    // Allow the UI to rebuild with the cleared state before proceeding.
    await Future.delayed(const Duration(milliseconds: 50));

    // 2. Parse the barcode to determine product code and potential expiry date.
    final gs1Parser = GS1Parser();
    final gs1Data = gs1Parser.parse(rawBarcodeValue);
    String productCodeToFetch;
    DateTime? expiryDateFromBarcode;

    if (gs1Data.gtin != null) {
      _showFlushbar(context, "GS1 Barcode Detected.", Colors.blue);
      productCodeToFetch = gs1Data.gtin!;
      expiryDateFromBarcode = gs1Data.expiryDate;
    } else {
      _showFlushbar(context, "Standard Barcode Detected.", Colors.blue);
      productCodeToFetch = rawBarcodeValue;
    }

    // 3. Fetch product data from the API. This function NO LONGER sets state.
    final productData = await _fetchProductData(productCodeToFetch);

    // 4. If data exists, download the image. This function NO LONGER sets state.
    XFile? downloadedImage;
    if (productData != null && productData['imageUrl'] != null) {
      downloadedImage = await _downloadImage(productData['imageUrl']!);
    }

    // 5. FINAL STEP: Update the UI with all the new data at once.
    if (!mounted) return;
    setState(() {
      if (productData != null) {
        nameController.text = productData['name'] ?? 'Name not in database';
        _selectedMeasurementType = 'Packaged';
        final weightData = productData['weightData'] as Map<String, String>?;
        if (weightData != null) {
          weightController.text = weightData['value']!;
          if (_weightUnitOptions.contains(weightData['unit'])) {
            _selectedWeightUnit = weightData['unit']!;
          }
        }
        _showFlushbar(context, "Product Found: ${nameController.text}", Colors.green);
      } else {
        _showFlushbar(context, "Product not found for code: $productCodeToFetch", Colors.orange);
      }

      // Set the image file (it will be null if download failed or no URL existed)
      imageFile = downloadedImage;

      // Set the expiry date from the barcode if it was found
      if (expiryDateFromBarcode != null) {
        scannedDateController.text = DateFormat('yyyy-MM-dd').format(expiryDateFromBarcode);
        _showFlushbar(context, "Expiry date found in barcode!", Colors.green);
      }

      isProcessing = false;
    });
  }

  /// Fetches product data from API and RETURNS it. Does not call setState.
  Future<Map<String, dynamic>?> _fetchProductData(String barcode) async {
    final url = Uri.https('world.openfoodfacts.org', '/api/v2/product/$barcode.json');
    try {
      final response = await http.get(url);
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['status'] == 1 && data['product'] != null) {
          final product = data['product'];
          return {
            'name': product['product_name'],
            'imageUrl': product['image_front_url'],
            'weightData': _parseWeightFromApi(product['quantity']),
          };
        }
      }
    } catch (e) {
      print("Error fetching product data: $e");
    }
    return null;
  }

  /// Downloads an image from a URL and RETURNS the XFile. Does not call setState.
  Future<XFile?> _downloadImage(String url) async {
    try {
      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200) {
        final tempDir = await getTemporaryDirectory();
        // Use a unique filename to prevent caching issues
        final filePath = '${tempDir.path}/product_image_${DateTime.now().millisecondsSinceEpoch}.jpg';
        final file = await File(filePath).writeAsBytes(response.bodyBytes);
        return XFile(file.path);
      }
    } catch (e) {
      print("Error downloading image: $e");
    }
    return null;
  }

  // (All other helper functions remain the same)
  Map<String, String>? _parseWeightFromApi(String? apiQuantity) { if (apiQuantity == null) return null; final regExp = RegExp(r'(\d+\.?\d*)\s*(g|kg|l|ml)', caseSensitive: false); final match = regExp.firstMatch(apiQuantity); if (match != null) { final value = match.group(1); final unit = match.group(2)?.toLowerCase(); if (value != null && unit != null) { return {'value': value, 'unit': unit}; } } return null; }
  Future<void> initializeCamera() async { if (_cameraController != null && _cameraController!.value.isInitialized) return; try { final status = await Permission.camera.request(); if (status != PermissionStatus.granted) throw Exception('Camera permission denied'); final cameras = await availableCameras(); if (cameras.isEmpty) throw Exception('No cameras available'); _cameraController = CameraController(cameras.first, ResolutionPreset.high, enableAudio: false); await _cameraController!.initialize(); if (!mounted) return; setState(() => isCameraInitialized = true); } catch (e) { print("Camera initialization error: $e"); if (mounted) _showFlushbar(context, "Camera error: ${e.toString()}", Colors.red); } }
  Future<void> captureAndScanExpiry() async { if (_cameraController == null || !_cameraController!.value.isInitialized || isProcessing) { _showFlushbar(context, "Camera not ready. Please wait.", Colors.orange); return; } try { setState(() => isProcessing = true); final image = await _cameraController!.takePicture(); await _processImageForExpiry(File(image.path)); } catch (e) { print("Error capturing expiry image with OCR: $e"); if (mounted) _showFlushbar(context, "OCR Error: $e", Colors.red); } finally { if (mounted) setState(() => isProcessing = false); } }
  Future<void> _processImageForExpiry(File image) async { try { final inputImage = InputImage.fromFile(image); final textRecognizer = GoogleMlKit.vision.textRecognizer(); final RecognizedText recognizedText = await textRecognizer.processImage(inputImage); await textRecognizer.close(); String expiryDate = _extractExpiryDate(recognizedText.text); if (mounted) { setState(() { scannedDateController.text = expiryDate.startsWith("20") ? expiryDate : ""; }); if (scannedDateController.text.isNotEmpty) { _showFlushbar(context, "Expiry date found: ${scannedDateController.text}", Colors.green); } else { _showFlushbar(context, "Could not find a valid expiry date in the scan.", Colors.orange); } } } catch (e) { print("Error processing image with OCR: $e"); if (mounted) _showFlushbar(context, "OCR Error: ${e.toString()}", Colors.red); } }
  String _extractExpiryDate(String text) { String cleanText = text .toUpperCase() .replaceAll(RegExp(r'(\d+)(ST|ND|RD|TH)'), r'$1') .replaceAll(RegExp(r'[\s\.\-/]'), ' ') .replaceAll(RegExp(r'\s+'), ' ') .trim(); const List<String> expiryKeywords = [ "GUNA SEBELUM", "TARIKH LUPUT", "BEST BEFORE", "USE BEFORE", "EXPIRY DATE", "BAIK SEBELUM", "TAMAT TEMPOH", "GUNA SBL", "BEST BY", "SELL BY", "EXP DATE", "EXPIRES", "EXPIRY", "USE BY", "LUPUT", "BBE", "BB", "SBL", "EXP", ]; const List<String> mfgKeywords = [ "MFG", "MFR", "MANUFACTURED", "MFD", "PROD", "PRODUCTION", "DIKILANGKAN" ]; final List<DateParsingRule> rules = [ DateParsingRule(regex: RegExp(r'\b(20\d{2})\s(\d{1,2})\s(\d{1,2})\b'), format: 'yyyy MM dd', priority: 10), DateParsingRule(regex: RegExp(r'\b(\d{1,2})\s+([A-Z]{3})\s+(20\d{2})\b'), format: 'dd MMM yyyy', priority: 9), DateParsingRule(regex: RegExp(r'\b([A-Z]{3})\s+(\d{1,2})\s+(20\d{2})\b'), format: 'MMM dd yyyy', priority: 9), DateParsingRule(regex: RegExp(r'\b(\d{1,2})\s+([A-Z]{3})\s+(\d{2})\b'), format: 'dd MMM yy', priority: 8), DateParsingRule(regex: RegExp(r'\b([A-Z]{3})\s+(\d{1,2})\s+(\d{2})\b'), format: 'MMM dd yy', priority: 8), DateParsingRule(regex: RegExp(r'\b(\d{2})([A-Z]{3})(\d{2})\b'), format: 'ddMMMyy', priority: 8), DateParsingRule(regex: RegExp(r'\b([A-Z]{3})(\d{2})(\d{2})\b'), format: 'MMMddyy', priority: 8), DateParsingRule(regex: RegExp(r'\b([A-Z]{3,9})\s+(20\d{2})\b'), format: 'MMMM yyyy', priority: 7, isMonthYearOnly: true), DateParsingRule(regex: RegExp(r'\b([A-Z]{3,9})\s+(\d{2})\b'), format: 'MMMM yy', priority: 7, isMonthYearOnly: true), DateParsingRule(regex: RegExp(r'\b(\d{1,2})\s+(20\d{2})\b'), format: 'MM yyyy', priority: 3, isMonthYearOnly: true), DateParsingRule(regex: RegExp(r'\b(20\d{2})(\d{2})(\d{2})\b'), format: 'yyyyMMdd', priority: 6), DateParsingRule(regex: RegExp(r'\b(\d{2})(\d{2})(20\d{2})\b'), format: 'ddMMyyyy', priority: 6), DateParsingRule(regex: RegExp(r'\b(\d{1,2})\s+(\d{1,2})\s+(20\d{2})\b'), format: 'dd MM yyyy', priority: 5), DateParsingRule(regex: RegExp(r'\b(\d{1,2})\s+(\d{1,2})\s+(20\d{2})\b'), format: 'MM dd yyyy', priority: 5), DateParsingRule(regex: RegExp(r'\b(\d{1,2})\s+(\d{1,2})\s+(\d{2})\b'), format: 'dd MM yy', priority: 4), DateParsingRule(regex: RegExp(r'\b(\d{1,2})\s+(\d{1,2})\s+(\d{2})\b'), format: 'MM dd yy', priority: 4), ]; List<DateCandidate> candidates = []; final today = DateTime.now(); final uniqueMatches = <String>{}; for (var rule in rules) { final matches = rule.regex.allMatches(cleanText); for (var match in matches) { String? originalDateString = match.group(0); if (originalDateString == null || uniqueMatches.contains(originalDateString)) continue; String stringToParse = originalDateString; if (rule.format.contains('M')) { stringToParse = stringToParse.split(' ').map((part) { if (part.contains(RegExp(r'[A-Z]')) && !part.contains(RegExp(r'[0-9]'))) { return part[0] + part.substring(1).toLowerCase(); } return part; }).join(' '); } try { DateTime parsedDate = DateFormat(rule.format, "en_US").parseStrict(stringToParse); if (rule.isMonthYearOnly) { parsedDate = DateTime(parsedDate.year, parsedDate.month, 1); } uniqueMatches.add(originalDateString); if (parsedDate.year < 2020 || parsedDate.year > (today.year + 20)) continue; int score = rule.priority; bool isNearKeyword(List<String> keywords, int maxDistance) { for (var keyword in keywords) { int keywordIndex = cleanText.indexOf(keyword); if (keywordIndex != -1) { int distance1 = match.start - (keywordIndex + keyword.length); if (distance1 >= 0 && distance1 <= maxDistance) return true; int distance2 = keywordIndex - match.end; if (distance2 >= 0 && distance2 <= maxDistance) return true; } } return false; } if (isNearKeyword(mfgKeywords, 10)) continue; if (isNearKeyword(expiryKeywords, 10)) score += 20; if (parsedDate.isAfter(today)) score += 2; candidates.add(DateCandidate(date: parsedDate, score: score)); } catch (e) { } } } final sixDigitMatches = RegExp(r'\b(\d{6})\b').allMatches(cleanText); for (var match in sixDigitMatches) { String dateStr = match.group(1)!; if (uniqueMatches.contains(dateStr)) continue; for (String format in ['ddMMyy', 'yyMMdd']) { try { DateTime parsedDate = DateFormat(format, "en_US").parseStrict(dateStr); if (parsedDate.year < 2020 || parsedDate.year > (today.year + 20)) continue; int score = 3; bool isNearKeyword(List<String> keywords, int maxDistance) { for (var keyword in keywords) { int keywordIndex = cleanText.indexOf(keyword); if (keywordIndex != -1) { int distance1 = match.start - (keywordIndex + keyword.length); if (distance1 >= 0 && distance1 <= maxDistance) return true; int distance2 = keywordIndex - match.end; if (distance2 >= 0 && distance2 <= maxDistance) return true; } } return false; } if(isNearKeyword(expiryKeywords, 10)) score += 20; if(parsedDate.isAfter(today)) score += 2; candidates.add(DateCandidate(date: parsedDate, score: score)); } catch(e) { } } uniqueMatches.add(dateStr); } if (candidates.isEmpty) return "No expiry date found"; candidates.sort((a, b) => b.score.compareTo(a.score)); return DateFormat('yyyy-MM-dd').format(candidates.first.date); }
  Future<void> addProductToDatabase() async { await dotenv.load(fileName: '.env'); String? serverIp = dotenv.env['ENVIRONMENT'] == 'dev' ? dotenv.env['DB_HOST_EMU'] : dotenv.env['DB_HOST_IP']; if (serverIp == null || serverIp.isEmpty) { _showFlushbar(context, "Server IP not configured.", Colors.red); return; } String? userId = SessionManager.getUserId(); if (userId == null) { _showFlushbar(context, "User session expired.", Colors.red); return; } if (nameController.text.trim().isEmpty) { _showFlushbar(context, "Product name is required.", Colors.red); return; } if (categoryController.text.trim().isEmpty) { _showFlushbar(context, "Product category is required.", Colors.red); return; } if (storageController.text.trim().isEmpty) { _showFlushbar(context, "Storage location is required.", Colors.red); return; } if (expiryItems.isEmpty) { _showFlushbar(context, "Please add at least one expiry batch.", Colors.orange); return; } String weightInputStr = weightController.text.trim(); String totalWeightInputStr = _totalWeightController.text.trim(); double weightInGramsForDb; if (_selectedMeasurementType == 'Packaged') { if (weightInputStr.isEmpty || (double.tryParse(weightInputStr) ?? 0) <= 0) { _showFlushbar(context, "Valid Weight per Package (>0) is required.", Colors.red); return; } try { double weightValue = double.parse(weightInputStr); weightInGramsForDb = _convertToGrams(weightValue, _selectedWeightUnit); } catch (e) { _showFlushbar(context, "Invalid weight format.", Colors.red); return; } } else { if (totalWeightInputStr.isEmpty || (double.tryParse(totalWeightInputStr) ?? 0) <= 0) { _showFlushbar(context, "Valid Total Weight (>0g) is required for Countable items.", Colors.red); return; } if (weightInputStr.isEmpty || (double.tryParse(weightInputStr) ?? 0) <= 0) { _showFlushbar(context, "Weight per unit is invalid.", Colors.red); return; } weightInGramsForDb = double.parse(weightInputStr); } String price = priceController.text.trim(); String apiUrl = "http://$serverIp/waste_less_chef/add_product1.php"; try { var request = http.MultipartRequest("POST", Uri.parse(apiUrl)); final Map<String, String> fieldsToPrint = { "user_id": userId, "name": nameController.text.trim(), "category": categoryController.text.trim(), "storage_location": storageController.text.trim(), "price": price.isEmpty ? "0.00" : price, "measurement_type": _selectedMeasurementType!, "weight": weightInGramsForDb.toStringAsFixed(2), }; if (_selectedMeasurementType == 'Countable') { fieldsToPrint["total_weight"] = totalWeightInputStr; } for (int i = 0; i < expiryItems.length; i++) { fieldsToPrint['expiry_date[$i]'] = expiryItems[i].expiryDate; fieldsToPrint['quantity[$i]'] = expiryItems[i].quantity; } request.fields.addAll(fieldsToPrint); if (imageFile != null) { request.files.add(await http.MultipartFile.fromPath("front_image", imageFile!.path)); } var response = await request.send(); var responseBody = await response.stream.bytesToString(); if (response.statusCode == 200) { var jsonResponse; try { jsonResponse = jsonDecode(responseBody); } catch (e) { _showFlushbar(context, "Server returned invalid data. Check debug console.", Colors.red); return; } if (jsonResponse is Map && jsonResponse.containsKey("success") && jsonResponse["success"] == true) { _showFlushbar(context, "Product added successfully!", Colors.green); if (!mounted) return; setState(() { nameController.clear(); priceController.clear(); storageController.clear(); categoryController.clear(); scannedDateController.clear(); expiryQuantityController.text = "1"; _selectedMeasurementType = 'Packaged'; _totalWeightController.clear(); weightController.clear(); _selectedWeightUnit = 'g'; expiryItems.clear(); imageFile = null; }); } else { _showFlushbar(context, "Server Error: ${jsonResponse["message"] ?? "Unknown error"}", Colors.red); } } else { _showFlushbar(context, "Server Error: Code ${response.statusCode}. See debug console.", Colors.red); } } catch (e) { _showFlushbar(context, "Failed to connect to the server. Check your network.", Colors.red); } }
  double _convertToGrams(double value, String unit) { switch (unit.toLowerCase()) { case 'kg': return value * 1000; case 'l': return value * 1000; case 'ml': return value; case 'g': default: return value; } }
  void _recalculateWeightPerUnitOnQuantityChange() { if (_selectedMeasurementType == 'Countable' && _totalWeightController.text.isNotEmpty && expiryQuantityController.text.isNotEmpty) { try { double totalWeight = double.parse(_totalWeightController.text); int currentBatchQuantity = int.tryParse(expiryQuantityController.text) ?? 0; int totalOverallQuantity = expiryItems.fold(0, (sum, item) => sum + (int.tryParse(item.quantity) ?? 0)); totalOverallQuantity += currentBatchQuantity; if (totalOverallQuantity > 0 && totalWeight > 0) { double weightPerUnit = totalWeight / totalOverallQuantity; if(mounted) { setState(() { weightController.text = weightPerUnit.toStringAsFixed(2); }); } } else { if(mounted) setState(() => weightController.clear()); } } catch (e) { if(mounted) setState(() => weightController.clear()); } } }
  void _addExpiryItemToList() { final String date = scannedDateController.text.trim(); final String quantity = expiryQuantityController.text.trim(); final int? quantityValue = int.tryParse(quantity); if (date.isEmpty || !date.startsWith("20")) { _showFlushbar(context, "Please scan or enter a valid expiry date.", Colors.orange); return; } if (quantity.isEmpty || quantityValue == null || quantityValue <= 0) { _showFlushbar(context, "Please enter a valid quantity (> 0).", Colors.orange); return; } if (expiryItems.any((item) => item.expiryDate == date)) { _showFlushbar(context, "This expiry date already exists.", Colors.orange); return; } if (!mounted) return; setState(() { expiryItems.add(ExpiryItem(expiryDate: date, quantity: quantity)); scannedDateController.clear(); expiryQuantityController.text = "1"; _calculateWeightPerUnit(); }); _showFlushbar(context, "Expiry date added.", Colors.green); }
  void _removeExpiryItem(int index) { if (!mounted) return; setState(() { expiryItems.removeAt(index); _calculateWeightPerUnit(); }); _showFlushbar(context, "Expiry date removed.", Colors.grey); }
  void _showFlushbar(BuildContext context, String message, Color color) { if (!mounted) return; Flushbar( message: message, duration: const Duration(seconds: 3), flushbarPosition: FlushbarPosition.TOP, backgroundColor: color, margin: const EdgeInsets.all(10), borderRadius: BorderRadius.circular(8), dismissDirection: FlushbarDismissDirection.HORIZONTAL, ).show(context); }
  void _calculateWeightPerUnit() { if (!mounted) return; if (_selectedMeasurementType == 'Countable' && _totalWeightController.text.isNotEmpty) { int totalQuantityFromList = expiryItems.fold(0, (sum, item) => sum + (int.tryParse(item.quantity) ?? 0)); if (totalQuantityFromList > 0) { try { double totalWeight = double.parse(_totalWeightController.text); if (totalWeight > 0) { double weightPerUnit = totalWeight / totalQuantityFromList; setState(() => weightController.text = weightPerUnit.toStringAsFixed(2)); } else { setState(() => weightController.clear()); } } catch (e) { setState(() => weightController.clear()); } } else { if (expiryQuantityController.text.trim().isEmpty || (int.tryParse(expiryQuantityController.text.trim()) ?? 0) == 0) { setState(() => weightController.clear()); } } } }

  @override
  void dispose() {
    if (_cameraController != null) _cameraController!.dispose();
    nameController.dispose(); priceController.dispose(); storageController.dispose(); categoryController.dispose(); scannedDateController.dispose(); expiryQuantityController.dispose(); weightController.dispose(); _totalWeightController.dispose();
    _totalWeightController.removeListener(_calculateWeightPerUnit);
    expiryQuantityController.removeListener(_recalculateWeightPerUnitOnQuantityChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    int totalQuantityDisplay = expiryItems.fold(0, (sum, item) => sum + (int.tryParse(item.quantity) ?? 0));
    return Scaffold(
      body: Stack(
        children: [
          if (isCameraInitialized && _cameraController != null && _cameraController!.value.isInitialized)
            Positioned.fill(child: CameraPreview(_cameraController!))
          else
            Container(color: Colors.black, child: const Center(child: Text("Camera Inactive", style: TextStyle(color: Colors.white)))),
          Positioned(bottom: 230, left: 0, right: 0, child: Center(child: FloatingActionButton.extended(heroTag: "barcode_scanner_fab", onPressed: isProcessing ? null : _scanBarcodeAndFetchInfo, icon: const Icon(Icons.qr_code_scanner), label: const Text("Scan Barcode"), backgroundColor: isProcessing ? Colors.grey : Colors.green,),),),
          Positioned(bottom: 170, left: 0, right: 0, child: Center(child: FloatingActionButton.extended(heroTag: "ocr_expiry_fab", onPressed: isProcessing ? null : captureAndScanExpiry, icon: const Icon(Icons.date_range), label: const Text("Scan Expiry (OCR)"), backgroundColor: isProcessing ? Colors.grey : Colors.orange),),),
          DraggableScrollableSheet(
            initialChildSize: 0.25, minChildSize: 0.25, maxChildSize: 0.95,
            builder: (BuildContext context, ScrollController scrollController) {
              return Container(
                decoration: BoxDecoration(color: Colors.white, borderRadius: const BorderRadius.only(topLeft: Radius.circular(20), topRight: Radius.circular(20)), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.1), blurRadius: 10, spreadRadius: 2)]),
                child: SingleChildScrollView(
                  controller: scrollController,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(child: Container(width: 40, height: 5, margin: const EdgeInsets.only(bottom: 10), decoration: BoxDecoration(color: Colors.grey[300], borderRadius: BorderRadius.circular(5)))),
                        const Center(child: Text("Product Details", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
                        const SizedBox(height: 16),
                        Center(child: Stack(alignment: Alignment.center, children: [CircleAvatar(radius: 50, backgroundColor: Colors.grey[200], backgroundImage: imageFile != null ? FileImage(File(imageFile!.path)) : null, child: imageFile == null ? Icon(Icons.fastfood, size: 40, color: Colors.grey[600]) : null), if (imageFile != null) Positioned(bottom: -5, right: -5, child: CircleAvatar(radius: 18, backgroundColor: Colors.redAccent, child: IconButton(icon: const Icon(Icons.delete, color: Colors.white, size: 18), padding: EdgeInsets.zero, constraints: const BoxConstraints(), onPressed: () => setState(() => imageFile = null)))),]),),
                        const SizedBox(height: 20),
                        _buildTextField(nameController, "Product Name*", isRequired: true),
                        Padding(padding: const EdgeInsets.only(bottom: 16), child: DropdownButtonFormField<String>(value: _selectedMeasurementType, items: _measurementOptions.map((String type) => DropdownMenuItem<String>(value: type, child: Text(type))).toList(), onChanged: (String? newValue) {if (newValue != null) {setState(() {_selectedMeasurementType = newValue; _totalWeightController.clear(); weightController.clear(); _selectedWeightUnit = 'g'; _calculateWeightPerUnit();});}}, decoration: InputDecoration(labelText: "Measurement Type*", border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)), contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16)), validator: (value) => value == null ? 'Please select a type' : null,),),
                        if (_selectedMeasurementType == 'Countable') ...[_buildTextField(_totalWeightController, "Total Weight (g)*", isRequired: true, keyboardType: const TextInputType.numberWithOptions(decimal: true)), _buildTextField(weightController, "Weight per Unit (g) - Auto", isRequired: false, keyboardType: const TextInputType.numberWithOptions(decimal: true), enabled: false),] else ...[Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(flex: 3, child: _buildTextField(weightController, "Weight per Package*", isRequired: true, keyboardType: const TextInputType.numberWithOptions(decimal: true)),), const SizedBox(width: 8), Expanded(flex: 2, child: Padding(padding: const EdgeInsets.only(bottom: 16.0), child: DropdownButtonFormField<String>(value: _selectedWeightUnit, items: _weightUnitOptions.map((String unit) => DropdownMenuItem<String>(value: unit, child: Text(unit))).toList(), onChanged: (String? newValue) {if (newValue != null) setState(() => _selectedWeightUnit = newValue);}, decoration: InputDecoration(labelText: "Unit*", border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)), contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),), validator: (value) => value == null ? 'Unit?' : null,),),),],),],
                        _buildTextField(priceController, "Price (optional)", keyboardType: const TextInputType.numberWithOptions(decimal: true)),
                        DropdownButtonFormField<String>(value: storageController.text.isNotEmpty ? storageController.text : null, hint: const Text("Select Storage Location*"), items: ['Freezer', 'Pantry', 'Fridge'].map((String loc) => DropdownMenuItem(value: loc, child: Text(loc))).toList(), onChanged: (newValue) => setState(() => storageController.text = newValue!), decoration: InputDecoration(labelText: "Storage Location*", border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)), contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16)), validator: (value) => (value == null || value.isEmpty) ? 'Required' : null,),
                        const SizedBox(height: 16),
                        DropdownButtonFormField<String>(value: categoryController.text.isNotEmpty ? categoryController.text : null, hint: const Text("Select Category*"), items: ['Vegetable','Fruit','Dairy','Meat','Seafood','Grain','Beverage','Snack','Frozen Food','Canned Food','Condiment','Bakery','Nuts & Seeds','Pasta & Noodles','Spices & Herbs','Other'].map((String cat) => DropdownMenuItem(value: cat, child: Text(cat))).toList(), onChanged: (newValue) => setState(() => categoryController.text = newValue!), decoration: InputDecoration(labelText: "Category*", border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)), contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16)), validator: (value) => (value == null || value.isEmpty) ? 'Required' : null,),
                        const SizedBox(height: 24),
                        Padding(padding: const EdgeInsets.only(bottom: 16.0), child: InputDecorator(decoration: InputDecoration(labelText: "Total Quantity (from batches)", border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)), contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16)), child: Text(totalQuantityDisplay.toString(), style: const TextStyle(fontSize: 16)),),),
                        const SizedBox(height: 8),
                        _buildExpirySection(context),
                        const SizedBox(height: 24),
                        Center(child: SizedBox(width: 150, child: Container(decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFD4A373), Color(0xFFEEC373)], begin: Alignment.topLeft, end: Alignment.bottomRight), borderRadius: BorderRadius.circular(12)), child: ElevatedButton(onPressed: addProductToDatabase, style: ElevatedButton.styleFrom(backgroundColor: Colors.transparent, shadowColor: Colors.transparent, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)), padding: const EdgeInsets.symmetric(vertical: 16)), child: const Text("Add Item", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),),),),
                        const SizedBox(height: 10),
                        if (isProcessing) const Padding(padding: EdgeInsets.symmetric(vertical: 16.0), child: Center(child: CircularProgressIndicator())),
                      ],
                    ),
                  ),
                ),
              );
            },
          )
        ],
      ),
      bottomNavigationBar: BottomBar(),
    );
  }

  Widget _buildExpirySection(BuildContext context) { return Container( padding: const EdgeInsets.all(12), decoration: BoxDecoration(border: Border.all(color: Colors.grey.shade300), borderRadius: BorderRadius.circular(12)), child: Column( crossAxisAlignment: CrossAxisAlignment.start, children: [ Text('Expiry Dates & Quantities', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.grey.shade700)), const SizedBox(height: 12), Row(crossAxisAlignment: CrossAxisAlignment.start, children: [ Expanded(flex: 3, child: TextField( controller: scannedDateController, readOnly: true, decoration: InputDecoration( labelText: "Scanned Expiry Date", hintText: "Scan barcode or use OCR", border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)), contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12)))), const SizedBox(width: 8), Expanded(flex: 2, child: TextField( controller: expiryQuantityController, keyboardType: TextInputType.number, decoration: InputDecoration( labelText: "Qty*", hintText: "1", border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)), contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12)))), ]), const SizedBox(height: 12), Center( child: ElevatedButton.icon( onPressed: _addExpiryItemToList, icon: const Icon(Icons.add_circle_outline, size: 20), label: const Text('Add This Expiry Batch'), style: ElevatedButton.styleFrom( backgroundColor: Colors.green, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))))), const SizedBox(height: 16), if (expiryItems.isNotEmpty) const Divider(thickness: 1, height: 20), if (expiryItems.isEmpty) const Center(child: Padding(padding: EdgeInsets.symmetric(vertical: 8.0), child: Text("No expiry dates added yet.", style: TextStyle(color: Colors.grey)))) else ListView.builder( shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), itemCount: expiryItems.length, itemBuilder: (context, index) { final item = expiryItems[index]; return Card( margin: const EdgeInsets.symmetric(vertical: 4), elevation: 1, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)), child: ListTile( contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), title: Text("Date: ${item.expiryDate}", style: const TextStyle(fontWeight: FontWeight.w500)), subtitle: Text("Quantity: ${item.quantity}"), trailing: IconButton( icon: const Icon(Icons.delete_outline, color: Colors.redAccent), tooltip: "Remove this batch", onPressed: () => _removeExpiryItem(index)), dense: true)); }), ], ), ); }
  Widget _buildTextField(TextEditingController controller, String label, {bool isRequired = false, TextInputType keyboardType = TextInputType.text, bool enabled = true}) { return Padding( padding: const EdgeInsets.only(bottom: 16), child: TextField( controller: controller, keyboardType: keyboardType, enabled: enabled, decoration: InputDecoration( labelText: label, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)), contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16), filled: !enabled, fillColor: !enabled ? Colors.grey[200] : null)), ); }
}

class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key});
  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}
class _ScannerScreenState extends State<ScannerScreen> {
  final mobile_scanner.MobileScannerController _scannerController = mobile_scanner.MobileScannerController(
      formats: [
        mobile_scanner.BarcodeFormat.ean13, mobile_scanner.BarcodeFormat.ean8, mobile_scanner.BarcodeFormat.upcA, mobile_scanner.BarcodeFormat.upcA, mobile_scanner.BarcodeFormat.code128, mobile_scanner.BarcodeFormat.dataMatrix, mobile_scanner.BarcodeFormat.qrCode,
      ]
  );
  bool _isScanCompleted = false;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Point at a Barcode')),
      body: mobile_scanner.MobileScanner(
        controller: _scannerController,
        onDetect: (capture) {
          if (!_isScanCompleted) {
            final String? code = capture.barcodes.first.rawValue;
            if (code != null) {
              _isScanCompleted = true;
              Navigator.pop(context, code);
            }
          }
        },
      ),
    );
  }
  @override
  void dispose() {
    _scannerController.dispose();
    super.dispose();
  }
}