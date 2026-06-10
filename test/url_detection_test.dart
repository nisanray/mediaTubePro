import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:mediatube_pro/presentation/controllers/downloader_controller.dart';

void main() {
  test('DownloaderController auto URL detection matches expectations', () {
    DownloaderController.persistenceEnabled = false;
    final controller = Get.put(DownloaderController());

    // 1. YouTube Single Video URL
    controller.urlController.text = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ';
    expect(controller.detectedUrlKind.value, 'single');

    // 2. YouTube Shorts URL
    controller.urlController.text = 'https://youtube.com/shorts/tPEE9ZwTmy0';
    expect(controller.detectedUrlKind.value, 'single');

    // 3. YouTube Playlist URL
    controller.urlController.text = 'https://www.youtube.com/playlist?list=PL3KnTfyhrIlcudeMemKd6rZFGDWyK23vx';
    expect(controller.detectedUrlKind.value, 'playlist');

    // 4. YouTube Video + List Combo URL (should be treated as playlist)
    controller.urlController.text = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=PL3KnTfyhrIlcudeMemKd6rZFGDWyK23vx';
    expect(controller.detectedUrlKind.value, 'playlist');

    // 5. Short link youtu.be
    controller.urlController.text = 'https://youtu.be/dQw4w9WgXcQ';
    expect(controller.detectedUrlKind.value, 'single');

    // 6. Unknown domain, watch link
    controller.urlController.text = 'https://some-video-host.com/watch?v=123';
    expect(controller.detectedUrlKind.value, 'single');

    // 7. Unknown domain, playlist link
    controller.urlController.text = 'https://some-video-host.com/playlist?list=abc';
    expect(controller.detectedUrlKind.value, 'playlist');

    // 8. Empty input
    controller.urlController.text = '';
    expect(controller.detectedUrlKind.value, '');

    Get.delete<DownloaderController>();
  });
}
