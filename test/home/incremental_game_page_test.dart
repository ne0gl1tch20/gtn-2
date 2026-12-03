import 'package:flutter_test/flutter_test.dart';
import 'package:gtn_2/home/first_launch_welcome_page.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('first launch welcome introduces the new GTN2 identity', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(home: FirstLaunchWelcomePage(onContinue: () {})),
    );

    expect(find.text('WELCOME TO'), findsOneWidget);
    expect(find.text('GTN2'), findsOneWidget);
    expect(find.text('GET STARTED'), findsOneWidget);
  });

  testWidgets('resource confirmation explains signed package delivery', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var continued = false;

    await tester.pumpWidget(
      MaterialApp(
        home: ResourceDownloadConfirmationPage(
          onContinue: () async => continued = true,
        ),
      ),
    );

    expect(find.text('DOWNLOAD GAME RESOURCES'), findsOneWidget);
    expect(
      find.text('Signed game package · verified before launch'),
      findsOneWidget,
    );
    await tester.tap(find.text('DOWNLOAD AND CONTINUE'));
    await tester.pump();
    expect(continued, isTrue);
  });


}
