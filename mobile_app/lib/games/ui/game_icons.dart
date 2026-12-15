import 'package:flutter/material.dart';

IconData gameIcon(String key) {
  switch (key) {
    case 'grid':
      return Icons.grid_view;
    case 'image':
      return Icons.image;
    case 'pattern':
      return Icons.category;
    case 'words':
      return Icons.chat_bubble_outline;
    case 'numbers':
      return Icons.pin;
    case 'attention':
      return Icons.center_focus_strong;
    default:
      return Icons.today;
  }
}

const List<String> kLevelNames = <String>['', 'Very easy', 'Easy', 'Medium', 'Harder', 'Hardest'];
