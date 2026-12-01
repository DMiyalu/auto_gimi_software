import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../../firebase_options.dart';
import 'firebase_functions_config.dart';

/// Initialise Firebase. Exécuter `flutterfire configure` avant le premier lancement.
Future<void> initializeFirebase() async {
  if (Firebase.apps.isNotEmpty) return;
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  if (useFirebaseEmulators) await _connectToEmulators();
}

/// Tests locaux uniquement : `--dart-define=USE_FIREBASE_EMULATORS=true`
/// branche Auth, Firestore et Functions sur la Firebase Emulator Suite
/// (`firebase emulators:start --only auth,firestore,functions`). Désactivé
/// par défaut : aucun effet sur les builds normaux.
const bool useFirebaseEmulators = bool.fromEnvironment(
  'USE_FIREBASE_EMULATORS',
);

/// Hôte des émulateurs ; `10.0.2.2` = la machine hôte vue de l'émulateur
/// Android.
const String _emulatorHost = String.fromEnvironment(
  'FIREBASE_EMULATOR_HOST',
  defaultValue: '10.0.2.2',
);

Future<void> _connectToEmulators() async {
  debugPrint('[Firebase] Émulateurs locaux sur $_emulatorHost');
  await FirebaseAuth.instance.useAuthEmulator(_emulatorHost, 9099);
  FirebaseFirestore.instance.useFirestoreEmulator(_emulatorHost, 8080);
  FirebaseFunctions.instanceFor(
    region: FirebaseFunctionsConfig.region,
  ).useFunctionsEmulator(_emulatorHost, 5001);
}

/// Indique si Firebase est configuré pour cette plateforme.
bool get isFirebaseConfigured {
  try {
    DefaultFirebaseOptions.currentPlatform;
    return true;
  } on UnimplementedError {
    return false;
  } catch (_) {
    return false;
  }
}

void logFirebaseSetupHint() {
  if (kDebugMode && !isFirebaseConfigured) {
    debugPrint(
      '[Firebase] Exécutez `flutterfire configure` pour générer '
      'lib/firebase_options.dart',
    );
  }
}
