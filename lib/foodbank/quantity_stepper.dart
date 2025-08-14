// lib/foodbank/quantity_stepper.dart
import 'package:flutter/material.dart';

class QuantityStepper extends StatefulWidget {
  final double initialValue;
  final double minValue;
  final double maxValue;
  final ValueChanged<double> onChanged;
  final double step;
  final String? unit;
  final Color themeColor;

  const QuantityStepper({
    super.key,
    required this.initialValue,
    this.minValue = 0.0,
    required this.maxValue,
    required this.onChanged,
    this.step = 1.0,
    this.unit,
    this.themeColor = Colors.teal, // Default theme color
  });

  @override
  State<QuantityStepper> createState() => _QuantityStepperState();
}

class _QuantityStepperState extends State<QuantityStepper> {
  late double _currentValue;

  @override
  void initState() {
    super.initState();
    _currentValue = widget.initialValue.clamp(widget.minValue, widget.maxValue);
  }

  // Ensure internal state updates if initialValue from parent changes
  @override
  void didUpdateWidget(covariant QuantityStepper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialValue != oldWidget.initialValue) {
      setState(() {
        _currentValue = widget.initialValue.clamp(widget.minValue, widget.maxValue);
      });
    }
  }

  void _increment() {
    if (_currentValue < widget.maxValue) {
      setState(() {
        _currentValue = (_currentValue + widget.step).clamp(widget.minValue, widget.maxValue);
        widget.onChanged(_currentValue);
      });
    }
  }

  void _decrement() {
    if (_currentValue > widget.minValue) {
      setState(() {
        _currentValue = (_currentValue - widget.step).clamp(widget.minValue, widget.maxValue);
        widget.onChanged(_currentValue);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: Icon(Icons.remove_circle_outline, color: _currentValue <= widget.minValue ? Colors.grey : widget.themeColor),
          onPressed: _currentValue <= widget.minValue ? null : _decrement,
          padding: EdgeInsets.zero,
          constraints: BoxConstraints(),
        ),
        SizedBox(width: 8),
        Text(
          '${_currentValue.toStringAsFixed(_currentValue.truncateToDouble() == _currentValue ? 0 : 1)}${widget.unit != null ? " ${widget.unit}" : ""}',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        SizedBox(width: 8),
        IconButton(
          icon: Icon(Icons.add_circle_outline, color: _currentValue >= widget.maxValue ? Colors.grey : widget.themeColor),
          onPressed: _currentValue >= widget.maxValue ? null : _increment,
          padding: EdgeInsets.zero,
          constraints: BoxConstraints(),
        ),
      ],
    );
  }
}