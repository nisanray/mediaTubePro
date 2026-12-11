import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../../core/utils/binary_locator.dart';

class YtDlpDatasource {
  Process? _process;
  final String ytDlpPath;
  final String ffmpegPath;

  static const String _appName = 'MediaTube';

  YtDlpDatasource({String? ytDlpPath, String? ffmpegPath})
    : ytDlpPath = ytDlpPath ?? BinaryLocator.ytDlpPath,
      ffmpegPath = ffmpegPath ?? BinaryLocator.ffmpegPath;

  /// Spawns the process and yields a stream of raw string updates
  Stream<String> startDownload({
    required String url,
    required String outputFolder,
    required String qualityFormat,
    required String qualityLabel,
    bool extractAudio = false,
    bool singleVideoOnly = true,
    String? outputNameOverride,
    String? preferredFormat,
    String? preferredCodec,
  }) async* {
    Process? startedProcess;
    final safeQualityLabel = _sanitizeFilenamePart(
      qualityLabel,
    ).replaceAll(' ', '_');
    final safeAppName = _sanitizeFilenamePart(_appName).replaceAll(' ', '_');
    final safeOutputName = _sanitizeFilenamePart(outputNameOverride ?? '');
    final filenameStem = safeOutputName.isNotEmpty
        ? safeOutputName
        : '%(title)s';
    List<String> args = [
      '--print-json',
      '--no-warnings',
      url,
      '--newline', // Force newlines for easier stream parsing
      '--ignore-errors',
      '--no-colors',
      '-o',
      '$outputFolder/${filenameStem}_${safeQualityLabel}_${safeAppName}.%(ext)s',
    ];

    if (extractAudio) {
      args.addAll(['-x', '--audio-format', 'mp3', '--audio-quality', '320K']);
    } else {
      String mergeFormat = 'mp4';
      final pf = preferredFormat?.toLowerCase() ?? '';
      if (pf.contains('mkv')) {
        mergeFormat = 'mkv';
      } else if (pf.contains('webm')) {
        mergeFormat = 'webm';
      }
      args.addAll(['-f', qualityFormat, '--merge-output-format', mergeFormat]);
    }

    if (singleVideoOnly) {
      args.add('--no-playlist');
    } else {
      args.add('--yes-playlist');
    }

    if (ffmpegPath.isNotEmpty) {
      final ffmpegFile = File(ffmpegPath);
      final ffmpegDir = Directory(ffmpegPath);
      final ffmpegLocation = ffmpegFile.existsSync()
          ? ffmpegFile.parent.path
          : (ffmpegDir.existsSync()
                ? ffmpegDir.path
                : Directory(ffmpegPath).parent.path);

      args.addAll(['--ffmpeg-location', ffmpegLocation]);
    }

    try {
      if (ytDlpPath.trim().isNotEmpty) {
        final ytFile = File(ytDlpPath);
        final ytDir = Directory(ytDlpPath);
        final looksLikePath =
            ytDlpPath.contains(Platform.pathSeparator) ||
            ytDlpPath.contains('/');
        if (looksLikePath && !ytFile.existsSync() && !ytDir.existsSync()) {
          yield '[BINARY_ERROR] yt-dlp was not found at "$ytDlpPath". Open Settings and select a valid yt-dlp executable.';
          return;
        }
        if (looksLikePath && ytDir.existsSync()) {
          yield '[BINARY_ERROR] The selected yt-dlp path points to a folder, not an executable: "$ytDlpPath".';
          return;
        }
      }

      if (ffmpegPath.trim().isNotEmpty) {
        final ffmpegFile = File(ffmpegPath);
        final ffmpegDir = Directory(ffmpegPath);
        final looksLikePath =
            ffmpegPath.contains(Platform.pathSeparator) ||
            ffmpegPath.contains('/');
        if (looksLikePath &&
            !ffmpegFile.existsSync() &&
            !ffmpegDir.existsSync()) {
          yield '[BINARY_ERROR] FFmpeg was not found at "$ffmpegPath". Open Settings and select a valid FFmpeg executable or folder.';
          return;
        }
      }

      final process = await Process.start(ytDlpPath, args);
      startedProcess = process;
      _process = process;

      String? lastDiagnosticLine;

      // Merge stdout and stderr into a single stream of lines
      final stream = StreamGroup.merge([
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
        process.stderr.transform(utf8.decoder).transform(const LineSplitter()),
      ]);

      await for (final line in stream) {
        final trimmed = line.trim();
        if (trimmed.isNotEmpty &&
            !trimmed.startsWith('{') &&
            !trimmed.startsWith('[')) {
          lastDiagnosticLine = trimmed;
        }
        yield line;
      }

      final exitCode = await process.exitCode;
      if (exitCode != 0) {
        final detail =
            (lastDiagnosticLine != null && lastDiagnosticLine!.isNotEmpty)
            ? ' Last output: $lastDiagnosticLine'
            : '';
        yield '[EXEC_ERROR] yt-dlp exited with code $exitCode.$detail Check the log file for details or verify your custom yt-dlp/FFmpeg paths.';
      } else {
        yield '[DONE]';
      }
    } on ProcessException catch (e) {
      yield '[BINARY_ERROR] Could not start yt-dlp: ${e.message}. Verify the selected executable in Settings.';
    } on FileSystemException catch (e) {
      yield '[BINARY_ERROR] yt-dlp/FFmpeg file access failed: ${e.message}. Check permissions and the selected binary path.';
    } catch (e) {
      yield '[FATAL] Unexpected download failure: $e';
    } finally {
      final process = startedProcess;
      if (process != null) {
        if (identical(_process, process)) {
          _process = null;
        }
      }
    }
  }

  Future<void> cancel({bool forceKill = true}) async {
    final process = _process;
    _process = null;
    if (process == null) return;

    if (forceKill) {
      await _killProcessTree(process);
      return;
    }

    await _terminateProcess(process);
  }

  Future<void> _terminateProcess(Process process) async {
    final terminated = process.kill(ProcessSignal.sigterm);
    if (terminated) {
      await process.exitCode.timeout(
        const Duration(milliseconds: 400),
        onTimeout: () => -1,
      );
      return;
    }
    try {
      process.kill(ProcessSignal.sigkill);
    } catch (_) {}
  }

  Future<void> _killProcessTree(Process process) async {
    final pid = process.pid;

    if (Platform.isWindows) {
      try {
        await Process.run('taskkill', ['/PID', '$pid', '/T', '/F']);
      } catch (_) {
        try {
          process.kill(ProcessSignal.sigkill);
        } catch (_) {}
      }
      return;
    }

    // Unix/macOS: explicitly terminate child processes (e.g. ffmpeg)
    // spawned by yt-dlp before killing the parent process.
    try {
      await Process.run('pkill', ['-TERM', '-P', '$pid']);
    } catch (_) {}

    final terminated = process.kill(ProcessSignal.sigterm);
    if (!terminated) {
      try {
        process.kill(ProcessSignal.sigkill);
      } catch (_) {}
      return;
    }

    try {
      await process.exitCode.timeout(const Duration(milliseconds: 400));
    } catch (_) {
      try {
        await Process.run('pkill', ['-KILL', '-P', '$pid']);
      } catch (_) {}
      try {
        process.kill(ProcessSignal.sigkill);
      } catch (_) {}
    }
  }

  String _sanitizeFilenamePart(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      return 'MediaTube';
    }

    return trimmed.replaceAll(RegExp(r'[\\/:*?"<>|]'), '-');
  }
}

// Utility to merge streams
class StreamGroup {
  static Stream<T> merge<T>(Iterable<Stream<T>> streams) {
    final controller = StreamController<T>();
    int completed = 0;
    for (final stream in streams) {
      stream.listen(
        controller.add,
        onError: controller.addError,
        onDone: () {
          completed++;
          if (completed == streams.length) controller.close();
        },
      );
    }
    return controller.stream;
  }
}
