import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:math'; // For max function
import 'package:intl/intl.dart';
import 'package:waste_less_chef/session_manager.dart';

// Helper extension for color manipulation (e.g., for touch effects)
extension ColorUtils on Color {
  Color darken([int percent = 10]) {
    assert(1 <= percent && percent <= 100);
    final p = percent / 100;
    return Color.fromARGB(
      alpha,
      (red * (1 - p)).round().clamp(0, 255),
      (green * (1 - p)).round().clamp(0, 255),
      (blue * (1 - p)).round().clamp(0, 255),
    );
  }

  Color lighten([int percent = 10]) {
    assert(1 <= percent && percent <= 100);
    final p = percent / 100;
    return Color.fromARGB(
      alpha,
      (red * (1 + p)).round().clamp(0, 255),
      (green * (1 + p)).round().clamp(0, 255),
      (blue * (1 + p)).round().clamp(0, 255),
    );
  }
}

class WasteAnalyticsPage extends StatefulWidget {
  static const routeName = '/waste-analytics';

  const WasteAnalyticsPage({super.key});

  @override
  _WasteAnalyticsPageState createState() => _WasteAnalyticsPageState();
}

class _WasteAnalyticsPageState extends State<WasteAnalyticsPage> {
  bool _isLoading = true;
  String? _errorMessage;
  String _selectedPeriod = 'Monthly';
  final List<String> _periods = ['Weekly', 'Monthly', 'Yearly'];

  // Data holders
  Map<String, dynamic>? _overallSummary;
  List<Map<String, dynamic>> _trendsRawData = [];
  List<FlSpot> _wasteTrendSpots = [];
  List<Map<String, dynamic>> _categoriesRawData = [];
  List<PieChartSectionData> _topWastedCategoriesSections = [];
  int? _touchedPieIndex;
  Map<String, dynamic>? _userContributions;
  Map<String, dynamic>? _wasteForecast; // Will hold { 'summary': {}, 'detailed_items': [] }

  String? _serverIpForImages; // To store server IP for image URLs if needed

  final List<Color> _categoryColors = [
    Colors.blue.shade400,
    Colors.red.shade400,
    Colors.green.shade400,
    Colors.orange.shade400,
    Colors.purple.shade400,
    Colors.teal.shade400,
    Colors.pink.shade300,
    Colors.amber.shade400,
    Colors.cyan.shade400,
    Colors.lime.shade400,
    Colors.indigo.shade300,
    Colors.brown.shade300,
  ];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    await dotenv.load(fileName: ".env");
    // Store the raw server IP for image construction if needed, ensure it has the scheme.
    String? rawServerIp = dotenv.env['ENVIRONMENT'] == 'dev'
        ? dotenv.env['DB_HOST_EMU']
        : dotenv.env['DB_HOST_IP'];

    _serverIpForImages = rawServerIp; // Keep this for potential image URL construction

    final String? userId = SessionManager.getUserId();

    if (rawServerIp == null || userId == null) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = "Configuration error: Server IP or User ID is missing from .env or session.";
      });
      return;
    }

    try {
      final results = await Future.wait([
        _fetchData(rawServerIp, userId, 'analytics/get_overall_summary.php'),
        _fetchData(rawServerIp, userId, 'analytics/get_waste_trends.php', queryParams: {'period': _selectedPeriod.toLowerCase()}),
        _fetchData(rawServerIp, userId, 'analytics/get_top_wasted_categories.php'),
        _fetchData(rawServerIp, userId, 'analytics/get_user_contributions.php'),
        _fetchData(rawServerIp, userId, 'analytics/get_waste_forecast.php'),
      ]);

      if (!mounted) return;

      _overallSummary = results[0] as Map<String, dynamic>?;

      if (results[1] != null && results[1] is List) {
        _trendsRawData = List<Map<String, dynamic>>.from(results[1] as List);
        _wasteTrendSpots = _trendsRawData.asMap().entries.map((entry) {
          return FlSpot(entry.key.toDouble(), (entry.value['wasted_items'] as num?)?.toDouble() ?? 0.0);
        }).toList();
      } else {
        _trendsRawData = [];
        _wasteTrendSpots = [];
      }

      if (results[2] != null && results[2] is List) {
        _categoriesRawData = List<Map<String, dynamic>>.from(results[2] as List);
        _topWastedCategoriesSections = _generatePieChartSections();
      } else {
        _categoriesRawData = [];
        _topWastedCategoriesSections = [];
      }

      _userContributions = results[3] as Map<String, dynamic>?;

      final rawForecastData = results[4];
      if (rawForecastData != null &&
          rawForecastData is Map<String, dynamic> &&
          rawForecastData.containsKey('summary') &&
          rawForecastData.containsKey('detailed_items')) {
        _wasteForecast = rawForecastData;
      } else {
        _wasteForecast = null;
        print("Waste forecast data is not in the expected format or is null. Received: $rawForecastData");
      }

      setState(() {
        _isLoading = false;
      });

    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = "Failed to load analytics data: ${e.toString()}";
        print("Error loading analytics: $e");
      });
    }
  }

  List<PieChartSectionData> _generatePieChartSections() {
    return _categoriesRawData.asMap().entries.map((entry) {
      final categoryData = entry.value;
      final idx = entry.key;
      double percentageValue = (categoryData['percentage'] as num?)?.toDouble() ?? 0.0;

      final isTouched = idx == _touchedPieIndex;
      final double radius = isTouched ? 65 : 60;
      final double fontSize = isTouched ? 12 : 11;
      final Color sectionColor = _categoryColors[idx % _categoryColors.length];

      return PieChartSectionData(
        color: isTouched ? sectionColor.lighten(5) : sectionColor,
        value: percentageValue,
        title: percentageValue > 0.04 ?'${(percentageValue * 100).toStringAsFixed(0)}%' : '',
        radius: radius,
        titleStyle: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.bold,
            color: Colors.white,
            shadows: const [Shadow(color: Colors.black54, blurRadius: 2, offset: Offset(1,1))]
        ),
        showTitle: true,
        borderSide: isTouched ? BorderSide(color: sectionColor.darken(20), width: 2) : BorderSide.none,
      );
    }).toList();
  }

  Future<dynamic> _fetchData(String serverIp, String userId, String endpoint, {Map<String, String>? queryParams}) async {
    try {
      Map<String, String> allQueryParams = {'user_id': userId};
      if (queryParams != null) {
        allQueryParams.addAll(queryParams);
      }

      String schemeCheckedServerIp = serverIp;
      if (!serverIp.startsWith('http://') && !serverIp.startsWith('https://')) {
        print("Warning: Server IP '$serverIp' is missing a scheme (http:// or https://). Defaulting to http://. Please update your .env file for robust configuration.");
        schemeCheckedServerIp = 'http://$serverIp';
      }

      final String baseUrl = schemeCheckedServerIp.endsWith('/')
          ? schemeCheckedServerIp.substring(0, schemeCheckedServerIp.length -1)
          : schemeCheckedServerIp;

      final String cleanEndpointPath = endpoint.startsWith('/') ? endpoint.substring(1) : endpoint;

      final String fullPath = '$baseUrl/waste_less_chef/$cleanEndpointPath';

      final uri = Uri.parse(fullPath).replace(queryParameters: allQueryParams);

      print("Fetching data from: $uri"); // For debugging

      final response = await http.get(uri, headers: {"Accept": "application/json"});

      if (response.statusCode == 200) {
        return json.decode(response.body);
      } else {
        print("Failed to load $endpoint: ${response.statusCode} ${response.body}");
        throw Exception('Failed to load $endpoint (Status ${response.statusCode})');
      }
    } catch (e) {
      print("Exception during fetch for $endpoint ($serverIp): $e");
      rethrow;
    }
  }


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('Waste Analytics', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        backgroundColor: const Color(0xFF5A8F7B),
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFF5A8F7B)))
          : _errorMessage != null
          ? Center(child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Text(_errorMessage!, style: const TextStyle(color: Colors.red, fontSize: 16), textAlign: TextAlign.center,),
      ))
          : RefreshIndicator(
        onRefresh: _loadData,
        color: const Color(0xFF5A8F7B),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16.0, 20.0, 16.0, 24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildOverallSummaryCard(),
              const SizedBox(height: 24),
              _buildSectionTitle('Waste Trends'),
              const SizedBox(height: 8),
              _buildPeriodSelector(),
              const SizedBox(height: 16),
              _buildWasteTrendsChart(),
              const SizedBox(height: 24),
              _buildSectionTitle('Top Wasted Categories'),
              const SizedBox(height: 16),
              _buildTopWastedCategoriesChart(),
              const SizedBox(height: 24),
              _buildSectionTitle('Your Positive Impact'),
              const SizedBox(height: 16),
              _buildUserContributionsCard(),
              const SizedBox(height: 24),
              _buildSectionTitle('Potential Waste Outlook (Next 7 Days)'),
              const SizedBox(height: 16),
              _buildWasteForecastCard(),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4.0),
      child: Text(
        title,
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: Colors.grey.shade800),
      ),
    );
  }

  Widget _buildPeriodSelector() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 4.0),
      decoration: BoxDecoration(
          color: Colors.grey.shade100,
          borderRadius: BorderRadius.circular(8.0),
          border: Border.all(color: Colors.grey.shade300)
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: _selectedPeriod,
          isExpanded: true,
          icon: const Icon(Icons.arrow_drop_down_rounded, color: Color(0xFF5A8F7B), size: 28),
          dropdownColor: Colors.white,
          items: _periods.map((String period) {
            return DropdownMenuItem<String>(
              value: period,
              child: Text(period, style: TextStyle(color: Colors.grey.shade800, fontSize: 15)),
            );
          }).toList(),
          onChanged: (String? newValue) {
            if (newValue != null && newValue != _selectedPeriod) {
              setState(() {
                _selectedPeriod = newValue;
              });
              _loadData();
            }
          },
        ),
      ),
    );
  }

  Widget _buildOverallSummaryCard() {
    if (_overallSummary == null) return _buildEmptyState("Overall summary data is not available.");

    double reductionPercentage = (_overallSummary!['waste_reduction_percentage_vs_last_month'] as num?)?.toDouble() ?? 0.0;
    String reductionText = reductionPercentage == 0
        ? "No change"
        : "${reductionPercentage.abs().toStringAsFixed(1)}% ${reductionPercentage < 0 ? 'reduction' : 'increase'}";
    Color reductionColor = reductionPercentage < 0 ? Colors.green.shade700 : (reductionPercentage > 0 ? Colors.red.shade700 : Colors.grey.shade700);

    return Card(
      elevation: 3,
      shadowColor: Colors.grey.withOpacity(0.3),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Summary (Last 30 Days)', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF5A8F7B))),
            const SizedBox(height: 12),
            _buildSummaryRow(
              icon: Icons.delete_outline_rounded,
              label: 'Items Wasted:',
              value: "${_overallSummary!['total_items_wasted_last_30_days'] ?? '0'}",
            ),
            const SizedBox(height: 4),
            _buildSummaryRow(
              icon: Icons.monetization_on_outlined,
              label: 'Est. Value Wasted:',
              value: "RM ${(_overallSummary!['estimated_value_wasted_last_30_days'] as num?)?.toStringAsFixed(2) ?? '0.00'}",
            ),
            const SizedBox(height: 4),
            _buildSummaryRow(
              icon: reductionPercentage == 0 ? Icons.horizontal_rule_rounded : (reductionPercentage < 0 ? Icons.trending_down_rounded : Icons.trending_up_rounded),
              label: 'Vs Last Month:',
              value: reductionText,
              valueColor: reductionColor,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryRow({required IconData icon, required String label, required String value, Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6.0),
      child: Row(
        children: [
          Icon(icon, color: const Color(0xFF5A8F7B), size: 22),
          const SizedBox(width: 10),
          Text('$label ', style: TextStyle(fontSize: 15, color: Colors.grey.shade600)),
          Expanded(
            child: Text(
              value,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: valueColor ?? Colors.black87),
              textAlign: TextAlign.end,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWasteTrendsChart() {
    if (_wasteTrendSpots.isEmpty) {
      return _buildEmptyState('No trend data available for the selected period.');
    }

    double maxY = 0;
    if (_wasteTrendSpots.isNotEmpty) {
      maxY = _wasteTrendSpots.map((spot) => spot.y).reduce((a, b) => a > b ? a : b);
      maxY = (maxY * 1.25).ceilToDouble();
      if (maxY < 5) maxY = 5;
    }

    return Container(
      height: 260,
      padding: const EdgeInsets.only(top: 20, right: 16, bottom: 10, left: 6),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(12),
      ),
      child: LineChart(
        LineChartData(
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              tooltipBgColor: Colors.blueGrey.shade800.withOpacity(0.9),
              getTooltipItems: (List<LineBarSpot> touchedBarSpots) {
                return touchedBarSpots.map((barSpot) {
                  final flSpot = barSpot;
                  if (flSpot.x.toInt() < 0 || flSpot.x.toInt() >= _trendsRawData.length) {
                    return null;
                  }
                  final dataPoint = _trendsRawData[flSpot.x.toInt()];
                  String xLabel = '';
                  String dateLabel = dataPoint['date_label'] as String? ?? '';

                  // --- MODIFIED SECTION FOR TOOLTIP ---
                  if (_selectedPeriod == 'Monthly') {
                    try {
                      final date = DateFormat('yyyy-MM-dd').parse(dateLabel);
                      xLabel = DateFormat.MMMd().format(date); // e.g., "Jan 15"
                    } catch (e) { xLabel = dateLabel; }
                  } else if (_selectedPeriod == 'Weekly') {
                    if (dateLabel.contains("-W")) {
                      var parts = dateLabel.split("-W");
                      if (parts.length == 2) {
                        xLabel = "W${parts[1]}, '${parts[0].substring(2)}";
                      } else { xLabel = dateLabel; }
                    } else { xLabel = dateLabel; }
                  } else { // Yearly
                    xLabel = dateLabel;
                  }
                  // --- END OF MODIFIED SECTION ---

                  return LineTooltipItem(
                    '${flSpot.y.toInt()} items\n',
                    const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                    children: [
                      TextSpan(
                        text: xLabel,
                        style: TextStyle(
                          color: Colors.grey[300],
                          fontWeight: FontWeight.normal,
                          fontSize: 11,
                        ),
                      ),
                    ],
                    textAlign: TextAlign.center,
                  );
                }).toList();
              },
            ),
            handleBuiltInTouches: true,
          ),
          gridData: FlGridData(
            show: true,
            drawVerticalLine: true,
            horizontalInterval: maxY > 0 ? (maxY / 4).floorToDouble().clamp(1,maxY) : 1,
            verticalInterval: _getBottomTitleInterval().toDouble().clamp(1, max(1.0, _wasteTrendSpots.length.toDouble() -1 )),
            getDrawingHorizontalLine: (value) => FlLine(color: Colors.grey.shade300, strokeWidth: 0.5),
            getDrawingVerticalLine: (value) => FlLine(color: Colors.grey.shade300, strokeWidth: 0.5),
          ),
          titlesData: FlTitlesData(
            show: true,
            bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 30, interval: _getBottomTitleInterval(), getTitlesWidget: _bottomTitleWidgets)),
            leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 32, getTitlesWidget: _leftTitleWidgets, interval: maxY > 0 ? (maxY / 4).floorToDouble().clamp(1,maxY): 1)),
            topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
          ),
          borderData: FlBorderData(show: true, border: Border.all(color: Colors.grey.shade300, width: 1)),
          minX: 0,
          maxX: (_wasteTrendSpots.length - 1).toDouble().clamp(0, double.infinity),
          minY: 0,
          maxY: maxY,
          lineBarsData: [
            LineChartBarData(
              spots: _wasteTrendSpots,
              isCurved: true,
              color: const Color(0xFF5A8F7B),
              barWidth: 3.5,
              isStrokeCapRound: true,
              dotData: FlDotData(show: _wasteTrendSpots.length < 15),
              belowBarData: BarAreaData(show: true, color: const Color(0xFF5A8F7B).withOpacity(0.15)),
            ),
          ],
        ),
      ),
    );
  }

  double _getBottomTitleInterval() {
    if (_wasteTrendSpots.isEmpty) return 1;
    int length = _wasteTrendSpots.length;
    if (length <= 1) return 1;

    // --- MODIFIED SECTION FOR BETTER MONTHLY INTERVALS ---
    if (_selectedPeriod == 'Monthly') {
      if (length <= 10) return 1; // Show every day if 10 days or less
      if (length <= 20) return 3; // Show every 3 days
      return 5; // Show every 5 days for a full month
    }
    // --- END OF MODIFIED SECTION ---

    if (length <= 7) return 1;
    if (length <= 14) return 2;
    return (length / 7).floorToDouble().clamp(1, length.toDouble());
  }

  Widget _bottomTitleWidgets(double value, TitleMeta meta) {
    const style = TextStyle(color: Colors.grey, fontWeight: FontWeight.bold, fontSize: 10);
    String text = '';
    int index = value.toInt();

    if (index >= 0 && index < _trendsRawData.length) {
      String dateLabel = _trendsRawData[index]['date_label'] as String? ?? '';

      // --- MODIFIED SECTION FOR BOTTOM TITLES ---
      if (_selectedPeriod == 'Monthly') {
        try {
          final date = DateFormat('yyyy-MM-dd').parse(dateLabel);
          text = DateFormat('d').format(date); // e.g., "15"
        } catch (e) { text = ''; }
      } else if (_selectedPeriod == 'Weekly') {
        if (dateLabel.contains("-W")) {
          var parts = dateLabel.split("-W");
          if (parts.length == 2) {
            text = "W${parts[1]}"; // Just show Wxx for brevity
          } else { text = dateLabel; }
        } else { text = dateLabel; }
      } else { // Yearly
        text = dateLabel.length == 4 ? "'${dateLabel.substring(2)}" : dateLabel; // e.g., '23
      }
      // --- END OF MODIFIED SECTION ---
    }
    return SideTitleWidget(axisSide: meta.axisSide, space: 8.0, child: Text(text, style: style));
  }

  Widget _leftTitleWidgets(double value, TitleMeta meta) {
    const style = TextStyle(color: Colors.grey, fontWeight: FontWeight.bold, fontSize: 10);
    return Text(value.toInt().toString(), style: style, textAlign: TextAlign.left);
  }

  Widget _buildTopWastedCategoriesChart() {
    if (_topWastedCategoriesSections.isEmpty) {
      return _buildEmptyState('No category data available.');
    }
    return Container(
      height: 210,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            flex: 2,
            child: PieChart(
              PieChartData(
                pieTouchData: PieTouchData(
                  touchCallback: (FlTouchEvent event, pieTouchResponse) {
                    setState(() {
                      if (!event.isInterestedForInteractions ||
                          pieTouchResponse == null ||
                          pieTouchResponse.touchedSection == null) {
                        _touchedPieIndex = -1;
                        _topWastedCategoriesSections = _generatePieChartSections();
                        return;
                      }
                      _touchedPieIndex = pieTouchResponse.touchedSection!.touchedSectionIndex;
                      _topWastedCategoriesSections = _generatePieChartSections();
                    });
                  },
                ),
                borderData: FlBorderData(show: false),
                sectionsSpace: 2.5,
                centerSpaceRadius: 35,
                sections: _topWastedCategoriesSections,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            flex: 1,
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: _categoriesRawData.length,
              itemBuilder: (context, index) {
                if (index < _categoriesRawData.length) {
                  final categoryName = _categoriesRawData[index]['category'] as String? ?? 'N/A';
                  final color = _categoryColors[index % _categoryColors.length];
                  return _buildLegendItem(color, categoryName);
                }
                return const SizedBox.shrink();
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLegendItem(Color color, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.5),
      child: Row(
        children: <Widget>[
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(3),
              color: color,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700, fontWeight: FontWeight.w500),
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUserContributionsCard() {
    if (_userContributions == null) return _buildEmptyState("Contribution data is not available.");
    return Card(
      elevation: 3,
      shadowColor: Colors.grey.withOpacity(0.3),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildContributionRow(
              icon: Icons.restaurant_menu_outlined,
              label: 'Recipes Used (Exp. Items):',
              value: "${_userContributions!['recipes_cooked_expiring_items'] ?? '0'}",
              color: Colors.green.shade600,
            ),
            const SizedBox(height: 4),
            _buildContributionRow(
              icon: Icons.volunteer_activism_outlined,
              label: 'Items Donated:',
              value: "${_userContributions!['items_donated'] ?? '0'}",
              color: Colors.blue.shade600,
            ),
            const SizedBox(height: 4),
            _buildContributionRow(
              icon: Icons.star_outline_rounded,
              label: 'Points Earned:',
              value: "${_userContributions!['points_earned_waste_reduction'] ?? '0'}",
              color: Colors.amber.shade700,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContributionRow({required IconData icon, required String label, required String value, required Color color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(width: 12),
          Expanded(child: Text(label, style: TextStyle(fontSize: 15, color: Colors.grey.shade700))),
          Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: color)),
        ],
      ),
    );
  }

  Widget _buildWasteForecastCard() {
    if (_wasteForecast == null ||
        !_wasteForecast!.containsKey('summary') ||
        !_wasteForecast!.containsKey('detailed_items')) {
      return _buildEmptyState("Waste forecast data is not available or in an unexpected format.");
    }

    final summary = _wasteForecast!['summary'] as Map<String, dynamic>;
    final detailedItems = (_wasteForecast!['detailed_items'] as List<dynamic>?)
        ?.map((item) => item as Map<String, dynamic>)
        .toList() ?? [];

    return Card(
      elevation: 3,
      shadowColor: Colors.orange.withOpacity(0.2),
      color: Colors.orange.shade50,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: Colors.orange.shade200, width: 0.8)
      ),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: Colors.orange.shade700, size: 26),
                const SizedBox(width: 10),
                Text('Heads Up!', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.orange.shade800)),
              ],
            ),
            const SizedBox(height: 12),
            _buildSummaryRow(
                icon: Icons.inventory_2_outlined,
                label: 'Total Items Expiring Soon:',
                value: "${summary['items_expiring_next_7_days'] ?? '0'}",
                valueColor: Colors.orange.shade900
            ),
            const SizedBox(height: 4),
            _buildSummaryRow(
                icon: Icons.price_change_outlined,
                label: 'Est. Value at Risk:',
                value: "RM ${(summary['estimated_value_expiring_next_7_days'] as num?)?.toStringAsFixed(2) ?? '0.00'}",
                valueColor: Colors.orange.shade900
            ),
            const SizedBox(height: 16),
            Text(
              detailedItems.isEmpty
                  ? "No specific items are flagged as expiring very soon."
                  : "The following items need attention:",
              style: TextStyle(fontSize: 14.5, color: Colors.orange.shade800, height: 1.4, fontWeight: FontWeight.w500),
            ),
            if (detailedItems.isNotEmpty) ...[
              const SizedBox(height: 10),
              _buildDetailedExpiringItemsList(detailedItems),
            ],
            const SizedBox(height: 12),
            Text(
              "Consider using these items in recipes or donating them to prevent waste.",
              style: TextStyle(fontSize: 14, color: Colors.orange.shade700, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailedExpiringItemsList(List<Map<String, dynamic>> items) {
    String baseImageUrl = "";
    if (_serverIpForImages != null) {
      String tempServerIp = _serverIpForImages!;
      if (!tempServerIp.startsWith('http://') && !tempServerIp.startsWith('https://')) {
        tempServerIp = 'http://$tempServerIp'; // Default to http
      }
      if (tempServerIp.endsWith('/')) {
        tempServerIp = tempServerIp.substring(0, tempServerIp.length - 1);
      }
      baseImageUrl = '$tempServerIp/waste_less_chef/uploads/';
    }


    return Container(
      constraints: BoxConstraints(maxHeight: 200),
      child: ListView.builder(
        shrinkWrap: true,
        physics: items.length > 3 ? const AlwaysScrollableScrollPhysics() : const NeverScrollableScrollPhysics(),
        itemCount: items.length,
        itemBuilder: (context, index) {
          final item = items[index];
          final String name = item['Name'] ?? 'Unknown Item';
          final int quantity = (item['Quantity'] as num?)?.toInt() ?? 0;
          final String expiryDateStr = item['Expiry_Date'] ?? '';
          final String? relativeImageUrl = item['ImageUrl'] as String?;

          String displayExpiry = 'Expiry: $expiryDateStr';
          int daysRemaining = -1;

          if (expiryDateStr.isNotEmpty) {
            try {
              final expiry = DateFormat('yyyy-MM-dd').parse(expiryDateStr);
              final now = DateTime.now();
              final today = DateTime(now.year, now.month, now.day);
              final expiryDay = DateTime(expiry.year, expiry.month, expiry.day);

              daysRemaining = expiryDay.difference(today).inDays;

              if (daysRemaining < 0) {
                displayExpiry = 'Expired ${DateFormat.MMMd().format(expiry)}';
              } else if (daysRemaining == 0) {
                displayExpiry = 'Expires Today!';
              } else if (daysRemaining == 1) {
                displayExpiry = 'Expires Tomorrow';
              } else {
                displayExpiry = 'Expires in $daysRemaining days (${DateFormat.MMMd().format(expiry)})';
              }
            } catch (e) {
              print("Error parsing expiry date '$expiryDateStr': $e");
            }
          }

          String? fullImageUrl;
          if (baseImageUrl.isNotEmpty && relativeImageUrl != null && relativeImageUrl.isNotEmpty) {
            String cleanRelativePath = relativeImageUrl.startsWith('/') ? relativeImageUrl.substring(1) : relativeImageUrl;
            fullImageUrl = baseImageUrl + cleanRelativePath;
          } else if (relativeImageUrl != null && (relativeImageUrl.startsWith('http://') || relativeImageUrl.startsWith('https://'))) {
            fullImageUrl = relativeImageUrl;
          }


          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 6.0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (fullImageUrl != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 10.0),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4.0),
                      child: Image.network(
                        fullImageUrl,
                        width: 40,
                        height: 40,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) =>
                            Container(width:40, height:40, color: Colors.grey.shade200, child: Icon(Icons.fastfood_outlined, size:20, color: Colors.grey.shade400)),
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(right: 10.0),
                    child: Icon(
                      (daysRemaining >= 0 && daysRemaining <= 1) ? Icons.crisis_alert_rounded
                          : (daysRemaining > 1 && daysRemaining <=3) ? Icons.warning_amber_rounded
                          : Icons.timer_outlined,
                      color: (daysRemaining >= 0 && daysRemaining <= 1) ? Colors.red.shade600
                          : (daysRemaining > 1 && daysRemaining <=3) ? Colors.orange.shade800
                          : Colors.grey.shade700,
                      size: 24,
                    ),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$name (Qty: $quantity)',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.grey.shade900),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      SizedBox(height: 2),
                      Text(
                        displayExpiry,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: (daysRemaining >= 0 && daysRemaining <= 1) ? Colors.red.shade700
                              : (daysRemaining > 1 && daysRemaining <=3) ? Colors.orange.shade900
                              : Colors.grey.shade700,
                          fontWeight: (daysRemaining >= 0 && daysRemaining <= 1) ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }


  Widget _buildEmptyState(String message) {
    return Container(
      height: 180,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(16.0),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.info_outline_rounded, size: 36, color: Colors.grey.shade400),
          const SizedBox(height: 10),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
          ),
        ],
      ),
    );
  }
}