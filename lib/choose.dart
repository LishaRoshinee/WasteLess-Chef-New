// choose.dart
import 'dart:async'; // For Timer
import 'package:flutter/material.dart';
import 'foodbank/foodbank_register.dart';
import 'register.dart';
import 'login.dart';
import 'rider/apply_rider.dart';
import 'request_food_page.dart'; // Import for the new page

class ChooseScreen extends StatefulWidget {
  const ChooseScreen({super.key});

  @override
  State<ChooseScreen> createState() => _ChooseScreenState();
}

class _ChooseScreenState extends State<ChooseScreen> {
  final GlobalKey _iconButtonKey = GlobalKey();
  Offset? _iconButtonOffset;
  Size? _iconButtonSize;

  bool _canShowHintWidget = true; // Controls if hint widget is in the tree
  double _hintOpacity = 0.0; // For fade animation
  Timer? _visibilityTimer;
  Timer? _removalTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      final RenderBox? iconRenderBox =
      _iconButtonKey.currentContext?.findRenderObject() as RenderBox?;

      if (iconRenderBox != null) {
        _iconButtonOffset = iconRenderBox.localToGlobal(Offset.zero);
        _iconButtonSize = iconRenderBox.size;

        Future.delayed(const Duration(milliseconds: 100), () {
          if (mounted) {
            setState(() {
              _hintOpacity = 1.0; // Trigger fade-in
            });
          }
        });

        _visibilityTimer = Timer(const Duration(seconds: 3), () {
          if (mounted) {
            setState(() {
              _hintOpacity = 0.0; // Trigger fade-out
            });
          }
          _removalTimer = Timer(const Duration(milliseconds: 400), () {
            if (mounted) {
              setState(() {
                _canShowHintWidget = false;
              });
            }
          });
        });
      } else {
        if (mounted) {
          setState(() {
            _canShowHintWidget = false;
          });
        }
      }
    });
  }

  @override
  void dispose() {
    _visibilityTimer?.cancel();
    _removalTimer?.cancel();
    super.dispose();
  }

  Widget _buildHintWidgetWithAnimation() {
    if (_iconButtonOffset == null || _iconButtonSize == null) {
      return const SizedBox.shrink();
    }

    const String hintText = 'Request Food Here';
    const TextStyle hintTextStyle = TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500);
    const double arrowIconSize = 15.0;
    const double internalPaddingHorizontal = 12.0;
    const double spacingAfterText = 8.0;

    TextPainter textPainter = TextPainter(
      text: const TextSpan(text: hintText, style: hintTextStyle),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout(minWidth: 0, maxWidth: 250);

    double textWidth = textPainter.width;
    double hintContentWidth = internalPaddingHorizontal +
        textWidth +
        spacingAfterText +
        arrowIconSize +
        internalPaddingHorizontal;

    const double hintBubbleEstimatedHeight = 42.0;

    final double iconTopEdge = _iconButtonOffset!.dy;
    final double iconLeftEdge = _iconButtonOffset!.dx;
    final double iconVerticalCenter = iconTopEdge + (_iconButtonSize!.height / 2);

    final double hintTopPosition = iconVerticalCenter - (hintBubbleEstimatedHeight / 2);
    const double spacingBetweenHintAndIcon = 10.0;
    final double hintLeftPosition =
        iconLeftEdge - hintContentWidth - spacingBetweenHintAndIcon;

    return Positioned(
      top: hintTopPosition,
      left: hintLeftPosition,
      child: AnimatedOpacity(
        opacity: _hintOpacity,
        duration: const Duration(milliseconds: 350),
        child: Material(
          elevation: 5.0,
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(10.0),
          child: Container(
            height: hintBubbleEstimatedHeight,
            padding: const EdgeInsets.symmetric(horizontal: internalPaddingHorizontal),
            decoration: BoxDecoration(
              // --- COLOR CHANGED HERE ---
              color: const Color(0xFF5A8F7B), // Using your app's theme green
              // --- END OF COLOR CHANGE ---
              borderRadius: BorderRadius.circular(10.0),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.15), // Slightly lighter shadow for lighter background
                  blurRadius: 6,
                  offset: const Offset(0, 3),
                )
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                const Text(hintText, style: hintTextStyle),
                const SizedBox(width: spacingAfterText),
                Icon(
                  Icons.arrow_forward_ios,
                  color: Colors.white, // White arrow still looks good
                  size: arrowIconSize,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Scaffold(
          backgroundColor: const Color(0xFFD4ECDD),
          appBar: AppBar(
            backgroundColor: const Color(0xFFD4ECDD),
            elevation: 0,
            automaticallyImplyLeading: false,
            actions: [
              Tooltip(
                message: 'Request Food Here',
                child: IconButton(
                  key: _iconButtonKey,
                  icon: const Icon(
                    Icons.volunteer_activism_outlined,
                    color: Color(0xFF5A8F7B),
                    size: 28,
                  ),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (context) => const RequestFoodPage()),
                    );
                  },
                ),
              ),
              const SizedBox(width: 12),
            ],
          ),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const SizedBox(height: 10),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Image.asset(
                        'images/logo2.gif',
                        height: 200,
                      ),
                      const SizedBox(height: 30),
                      ElevatedButton(
                        onPressed: () {
                          Navigator.push(context,
                              MaterialPageRoute(builder: (context) => RegisterPage()));
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF5A8F7B),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: const Text("Register", style: TextStyle(fontSize: 18)),
                      ),
                      const SizedBox(height: 15),
                      TextButton(
                        onPressed: () {
                          Navigator.push(context,
                              MaterialPageRoute(builder: (context) => LoginPage()));
                        },
                        child: const Text(
                          "Log in",
                          style: TextStyle(fontSize: 18, color: Colors.black87),
                        ),
                      ),
                    ],
                  ),
                  Column(
                    children: [
                      const Divider(thickness: 1.5, color: Color(0xFFB0B0B0)),
                      const SizedBox(height: 12),
                      const Text(
                        "Or join our platform as:",
                        style: TextStyle(fontSize: 16, color: Colors.black87),
                      ),
                      const SizedBox(height: 10),
                      TextButton.icon(
                        onPressed: () {
                          Navigator.push(context,
                              MaterialPageRoute(builder: (context) => const ApplyRiderPage()));
                        },
                        icon: const Icon(Icons.delivery_dining, size: 20, color: Color(0xFF5A8F7B)),
                        label: const Text(
                          "Apply as Rider",
                          style: TextStyle(fontSize: 16, color: Color(0xFF5A8F7B)),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          Navigator.push(context,
                              MaterialPageRoute(builder: (context) => const FoodbankRegisterPage()));
                        },
                        icon: const Icon(Icons.home_work, size: 20, color: Color(0xFF5A8F7B)),
                        label: const Text(
                          "Apply as Foodbank",
                          style: TextStyle(fontSize: 16, color: Color(0xFF5A8F7B)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),

        if (_canShowHintWidget && _iconButtonOffset != null)
          _buildHintWidgetWithAnimation(),
      ],
    );
  }
}