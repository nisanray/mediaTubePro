import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:mediatube_pro/presentation/controllers/logs_controller.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('mediatube_test_logs');
  });

  tearDown(() async {
    await tempDir.delete(recursive: true);
  });

  test('LogsController readTailOfFile correctly reads end of file and discards partial first line', () async {
    final logFile = File(p.join(tempDir.path, 'test_log.jsonl'));
    
    // Write 500 lines of data
    final linesToWrite = List.generate(500, (index) => '{"ts":"2026-06-10T12:00:00Z","line":"Log line $index"}');
    await logFile.writeAsString(linesToWrite.join('\n'));

    final controller = Get.put(LogsController());

    // Call readTailOfFile with a small buffer to force seeking
    final result = await controller.readTailOfFile(logFile, 600);

    expect(result, isNotEmpty);
    // Since we cut the file and discarded the first (partial) line, we should get the final lines,
    // and the last line should be "Log line 499".
    expect(result.last, contains('Log line 499'));
    
    // Verify it doesn't contain the first few lines
    expect(result.contains('{"ts":"2026-06-10T12:00:00Z","line":"Log line 0"}'), isFalse);

    Get.delete<LogsController>();
  });
}
