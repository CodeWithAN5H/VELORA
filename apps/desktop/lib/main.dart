import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'screens/launch_intro.dart';
import 'services/audio_service.dart';
import 'state/app_state.dart';
import 'theme/velora.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(VeloraApp(state: AppState()));
}

class VeloraApp extends StatelessWidget {
  const VeloraApp({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AppState>.value(value: state),
        ChangeNotifierProvider<AudioService>.value(value: state.audio),
      ],
      child: MaterialApp(
        title: 'VELORA — Voice, Reimagined.',
        debugShowCheckedModeBanner: false,
        theme: buildVeloraTheme(),
        home: const LaunchGate(),
      ),
    );
  }
}
