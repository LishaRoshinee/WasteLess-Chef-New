// lib/utils/string_utils.dart

extension StringCasingExtension on String? { // Make it an extension on String? for null safety
  String capitalizeFirstLetter() {
    if (this == null || this!.isEmpty) return this ?? '';
    return "${this![0].toUpperCase()}${this!.substring(1)}";
  }

  String toTitleCase() {
    if (this == null || this!.isEmpty) return this ?? '';
    return this!
        .split(' ')
        .where((word) => word.isNotEmpty)
        .map((word) => word.capitalizeFirstLetter()) // It will call the capitalizeFirstLetter on String (non-nullable)
        .join(' ');
  }
}