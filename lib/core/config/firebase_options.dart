import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Default [FirebaseOptions] for use with your Firebase apps.
/// Replace these values with your actual Firebase project credentials from Firebase Console.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      case TargetPlatform.windows:
        return windows;
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are not supported for this platform.',
        );
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyBADKB1BeGy0BEZ6zJ-yEQCTMYBrfo8Ijg',
    appId: '1:290210214000:web:cc923d0f059c40526844b5',
    messagingSenderId: '290210214000',
    projectId: 'athleteiq-app-b829f',
    authDomain: 'athleteiq-app-b829f.firebaseapp.com',
    storageBucket: 'athleteiq-app-b829f.firebasestorage.app',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyCawbKwry1gxN5suZRXdd8C6iWzHFH64GU',
    appId: '1:290210214000:android:a9afb29158150da46844b5',
    messagingSenderId: '290210214000',
    projectId: 'athleteiq-app-b829f',
    storageBucket: 'athleteiq-app-b829f.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSy-PLACEHOLDER_IOS_API_KEY_ATHLETEIQ',
    appId: '1:000000000000:ios:0000000000000000000000',
    messagingSenderId: '000000000000',
    projectId: 'athleteiq-app-b829f',
    storageBucket: 'athleteiq-app-b829f.firebasestorage.app',
    iosBundleId: 'com.athleteiq.athleteIq',
  );

  static const FirebaseOptions windows = FirebaseOptions(
    apiKey: 'AIzaSyBADKB1BeGy0BEZ6zJ-yEQCTMYBrfo8Ijg',
    appId: '1:290210214000:web:cc923d0f059c40526844b5',
    messagingSenderId: '290210214000',
    projectId: 'athleteiq-app-b829f',
    authDomain: 'athleteiq-app-b829f.firebaseapp.com',
    storageBucket: 'athleteiq-app-b829f.firebasestorage.app',
  );
}
