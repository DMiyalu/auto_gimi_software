import 'package:auto_mobile_software/core/presentation/tablet_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Size> _pumpAndMeasure(
  WidgetTester tester, {
  required Size screen,
  required bool enabled,
}) async {
  tester.view.physicalSize = screen;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  late Size seenByChild;
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => TabletFrame(enabled: enabled, child: child!),
      home: Builder(
        builder: (context) {
          seenByChild = MediaQuery.sizeOf(context);
          return const Scaffold(key: Key('page'));
        },
      ),
    ),
  );
  expect(
    tester.getSize(find.byKey(const Key('page'))).width,
    seenByChild.width,
  );
  return seenByChild;
}

void main() {
  testWidgets('desktop large : colonne centrée à la largeur tablette', (
    tester,
  ) async {
    final size = await _pumpAndMeasure(
      tester,
      screen: const Size(1600, 1000),
      enabled: true,
    );
    expect(size, const Size(kTabletFrameMaxWidth, 1000));
    final left = tester.getTopLeft(find.byKey(const Key('page'))).dx;
    expect(left, (1600 - kTabletFrameMaxWidth) / 2);
  });

  testWidgets('fenêtre plus étroite que la tablette : rendu inchangé', (
    tester,
  ) async {
    final size = await _pumpAndMeasure(
      tester,
      screen: const Size(500, 900),
      enabled: true,
    );
    expect(size, const Size(500, 900));
  });

  testWidgets('hors web : pleine largeur', (tester) async {
    final size = await _pumpAndMeasure(
      tester,
      screen: const Size(1600, 1000),
      enabled: false,
    );
    expect(size, const Size(1600, 1000));
  });
}
