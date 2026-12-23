import 'package:bathware_shop_erp/screens/login_screen.dart';
import 'package:bathware_shop_erp/state/erp_store.dart';
import 'package:bathware_shop_erp/theme/brand_theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _LogoBundle extends CachingAssetBundle {
  _LogoBundle({this.missingLogo = false});

  final bool missingLogo;
  final requested = <String>[];

  @override
  Future<ByteData> load(String key) {
    requested.add(key);
    if (key.contains('AssetManifest') ||
        (missingLogo && key == BrandColors.logoAssetPath)) {
      return Future.error(FlutterError('Unable to load asset: "$key".'));
    }
    return rootBundle.load(key);
  }
}

void main() {
  testWidgets('logo renders without an asset manifest', (tester) async {
    final bundle = _LogoBundle();
    await tester.pumpWidget(
      MaterialApp(
        home: DefaultAssetBundle(
          bundle: bundle,
          child: const Scaffold(body: StarGlobalLogo(size: 72)),
        ),
      ),
    );
    final context = tester.element(find.byType(StarGlobalLogo));
    await tester.runAsync(
      () => precacheImage(
        const ExactAssetImage(BrandColors.logoAssetPath),
        context,
      ),
    );
    await tester.pumpAndSettle();
    expect(bundle.requested, contains(BrandColors.logoAssetPath));
    expect(
      bundle.requested.where((key) => key.contains('AssetManifest')),
      isEmpty,
    );
    expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
    expect(tester.getSize(find.byType(StarGlobalLogo)), const Size(72, 72));
    expect(tester.takeException(), isNull);
  });

  for (final width in [900.0, 1280.0, 390.0]) {
    testWidgets('missing logo keeps login layout intact at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = ErpStore.inMemory();
      addTearDown(store.dispose);
      final bundle = _LogoBundle(missingLogo: true);
      await tester.pumpWidget(
        MaterialApp(
          home: DefaultAssetBundle(
            bundle: bundle,
            child: LoginScreen(store: store),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ErrorWidget), findsNothing);
      expect(find.byIcon(Icons.diamond_rounded), findsWidgets);
      expect(
        bundle.requested.where((key) => key.contains('AssetManifest')),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
