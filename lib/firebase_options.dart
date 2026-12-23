// File configured for Firebase project: bathware-erp-pos
// ignore_for_file: type=lint
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

class FirebaseOptions {
  final String apiKey;
  final String appId;
  final String messagingSenderId;
  final String projectId;
  final String? authDomain;
  final String? storageBucket;
  final String? measurementId;
  final String? iosBundleId;

  const FirebaseOptions({
    required this.apiKey,
    required this.appId,
    required this.messagingSenderId,
    required this.projectId,
    this.authDomain,
    this.storageBucket,
    this.measurementId,
    this.iosBundleId,
  });
}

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
      case TargetPlatform.macOS:
        return web;
      case TargetPlatform.linux:
        return web;
      default:
        return web;
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyC1D5AS7h75-NKRpmyEf5B6dk-7_au-Sfs',
    appId: '1:127382698336:web:e98d19e1acea568dc78605',
    messagingSenderId: '127382698336',
    projectId: 'bathware-erp-pos',
    authDomain: 'bathware-erp-pos.firebaseapp.com',
    storageBucket: 'bathware-erp-pos.firebasestorage.app',
    measurementId: 'G-TC11GME3KT',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyALxMauAnIghig1lJd4xKji8IYTVZLFDLc',
    appId: '1:127382698336:android:4cd0b436a989ad67c78605',
    messagingSenderId: '127382698336',
    projectId: 'bathware-erp-pos',
    storageBucket: 'bathware-erp-pos.firebasestorage.app',
  );
  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyC1D5AS7h75-NKRpmyEf5B6dk-7_au-Sfs',
    appId: '1:127382698336:web:e98d19e1acea568dc78605',
    messagingSenderId: '127382698336',
    projectId: 'bathware-erp-pos',
    storageBucket: 'bathware-erp-pos.firebasestorage.app',
    iosBundleId: 'com.example.bathwareShopErp',
  );

  static const FirebaseOptions windows = FirebaseOptions(
    apiKey: 'AIzaSyC1D5AS7h75-NKRpmyEf5B6dk-7_au-Sfs',
    appId: '1:127382698336:web:68d036aec4d68b56c78605',
    messagingSenderId: '127382698336',
    projectId: 'bathware-erp-pos',
    authDomain: 'bathware-erp-pos.firebaseapp.com',
    storageBucket: 'bathware-erp-pos.firebasestorage.app',
    measurementId: 'G-BY06VLKCRG',
  );
}
