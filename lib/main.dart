import 'package:flutter/material.dart';

import 'app.dart';
import 'data/database.dart';

late final AppDatabase db;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  db = AppDatabase();
  runApp(const MusicControlApp());
}
