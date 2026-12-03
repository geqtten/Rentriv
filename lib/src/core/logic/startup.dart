import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../data/api.dart';
import '../widget/root_context.dart';
import 'composition_root.dart';

Future<void> startup() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ru');
  runApp(RootContext(dependencies: composeDependencies(api: Api(apiAddress()))));
}
