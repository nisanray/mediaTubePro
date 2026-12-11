import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'package:mediatube_pro/main.dart';
import 'package:mediatube_pro/presentation/controllers/downloader_controller.dart';

void main() {
  testWidgets('App builds smoke test', (WidgetTester tester) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    DownloaderController.persistenceEnabled = false;
    await tester.pumpWidget(const MediaTubeApp());
    await tester.pumpAndSettle();

    expect(find.byType(MediaTubeApp), findsOneWidget);
    Get.reset();
  });
}
