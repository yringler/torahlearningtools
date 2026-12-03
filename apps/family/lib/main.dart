// FROZEN in step 0 (docs/family-app/03-plan.md §2.10).

import 'package:flutter/widgets.dart';

import 'services.dart';
import 'shell/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(FamilyApp(services: await Services.production()));
}
