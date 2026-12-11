import 'package:flutter/material.dart';

Color therapistAvailableColor(ThemeData theme) =>
    theme.brightness == Brightness.dark
    ? Colors.greenAccent.shade100
    : Colors.green.shade800;

Color therapistAssignedColor(ThemeData theme) =>
    theme.brightness == Brightness.dark
    ? Colors.blue.shade200
    : Colors.blue.shade800;
