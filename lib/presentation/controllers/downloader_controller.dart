import 'dart:async';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:uuid/uuid.dart';
import 'package:get_storage/get_storage.dart';
import '../../../core/utils/binary_locator.dart';
import '../../../domain/entities/download_task.dart';
import 'dart:io';
import 'history_controller.dart';
import 'settings_controller.dart';
import '../../../data/datasources/process/ytdlp_datasource.dart';
import '../../../data/repositories/download_repository_impl.dart';
import 'package:path/path.dart' as p;

// Choice for duplicate-task prompt when adding a URL already in the queue.
enum _DuplicateTaskChoice { skip, redownload, rename }

class DownloaderController extends GetxController {
  static bool persistenceEnabled = true;

  final urlController = TextEditingController();
  final RxString currentUrl = ''.obs;
  final RxBool singleVideoOnly = true.obs;
  final RxString detectedUrlKind = ''.obs;
  final RxString nextAddOverrideKind = ''.obs;

  // Replace the mock map with our strongly-typed Domain Entity
  final RxList<DownloadTask> downloadQueue = <DownloadTask>[].obs;

  // Map of active download subscriptions keyed by task id
  final Map<String, StreamSubscription<DownloadTask>> _activeDownloads = {};
  // Map of repositories to allow per-task cancellation
  final Map<String, DownloadRepositoryImpl> _taskRepositories = {};
  final Set<String> _cancelRequestedTaskIds = <String>{};

  @override
  void onInit() {
    super.onInit();
    if (persistenceEnabled) {
      // Load persisted queue
      try {
        final box = GetStorage();
        final raw = box.read('downloadQueue') as List<dynamic>?;
        if (raw != null) {
          final restored = raw
              .map(
                (e) =>
                    DownloadTask.fromJson(Map<String, dynamic>.from(e as Map)),
              )
              .toList();
          // Reset non-done tasks to pending
          for (final t in restored) {
            final normalized = (t.status == DownloadStatus.done)
                ? t
                : t.copyWith(status: DownloadStatus.pending);
            downloadQueue.add(normalized);
          }
          // Schedule any pending tasks
          _scheduleNext();
        }
      } catch (_) {}

      // Persist queue on changes
      ever(downloadQueue, (_) => _persistQueue());
    }

    urlController.addListener(() {
      final text = urlController.text.trim();
      currentUrl.value = text;
      _autoDetectUrlMode(text);
    });
  }

  Future<void> addToQueue() async {
    final normalizedUrl = currentUrl.value.trim();
    if (normalizedUrl.isEmpty) return;

    final overrideKind = nextAddOverrideKind.value.trim();
    final detectedKind = _detectUrlKind(normalizedUrl);
    final selectedKind = overrideKind.isNotEmpty
        ? overrideKind
        : (detectedKind ?? await _promptUnknownUrlKind());
    if (selectedKind == null) return;

    final isSingle = selectedKind != 'playlist';
    if (singleVideoOnly.value != isSingle) {
      singleVideoOnly.value = isSingle;
    }

    final detectionMeta = <String, dynamic>{
      'kind': selectedKind,
      'source': overrideKind.isNotEmpty
          ? 'override'
          : (detectedKind == null ? 'prompt' : 'auto'),
      'detectedAt': DateTime.now().toIso8601String(),
    };

    final existingVideo = _findExistingVideo(normalizedUrl);
    String? requestedOutputName;
    if (existingVideo != null) {
      final duplicateChoice = await _promptDuplicateTaskChoice(existingVideo);
      if (duplicateChoice == _DuplicateTaskChoice.skip) {
        return;
      }
      if (duplicateChoice == _DuplicateTaskChoice.rename) {
        requestedOutputName = await _promptRenameOutputName();
        if (requestedOutputName == null || requestedOutputName.trim().isEmpty) {
          return;
        }
      }
    }

    final newTask = DownloadTask(
      id: const Uuid().v4(),
      url: normalizedUrl,
      status: DownloadStatus.pending,
      singleVideoOnly: isSingle,
      metadata: {
        'linkDetection': detectionMeta,
        if (requestedOutputName != null)
          'requestedOutputName': requestedOutputName.trim(),
      },
    );

    downloadQueue.insert(0, newTask);
    urlController.clear();
    detectedUrlKind.value = '';
    nextAddOverrideKind.value = '';

    // Try to schedule downloads according to concurrency limits
    _scheduleNext();
  }

  void setNextAddOverrideKind(String? kind) {
    nextAddOverrideKind.value = (kind ?? '').trim();
  }

  Future<String?> _promptUnknownUrlKind() async {
    return Get.dialog<String>(
      AlertDialog(
        title: const Text('Choose link type'),
        content: const Text(
          'Could not auto-detect this URL. Download as single video or playlist?',
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back<String?>(result: null),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Get.back(result: 'playlist'),
            child: const Text('Playlist'),
          ),
          ElevatedButton(
            onPressed: () => Get.back(result: 'single'),
            child: const Text('Single'),
          ),
        ],
      ),
      barrierDismissible: true,
    );
  }

  Future<_DuplicateTaskChoice?> _promptDuplicateTaskChoice(
    _ExistingVideoMatch existingVideo,
  ) async {
    final contextLabel = existingVideo.source == _ExistingVideoSource.queue
        ? 'already exists in the queue'
        : 'was downloaded before';
    final details = existingVideo.task.filename.trim().isEmpty
        ? existingVideo.task.url
        : existingVideo.task.filename;
    return Get.dialog<_DuplicateTaskChoice>(
      AlertDialog(
        title: const Text('Video already exists'),
        content: Text('This video $contextLabel:\n\n$details'),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: _DuplicateTaskChoice.skip),
            child: const Text('Skip'),
          ),
          TextButton(
            onPressed: () => Get.back(result: _DuplicateTaskChoice.redownload),
            child: const Text('Redownload'),
          ),
          ElevatedButton(
            onPressed: () => Get.back(result: _DuplicateTaskChoice.rename),
            child: const Text('Rename'),
          ),
        ],
      ),
      barrierDismissible: true,
    );
  }

  Future<String?> _promptRenameOutputName() {
    final renameController = TextEditingController();
    return Get.dialog<String>(
      AlertDialog(
        title: const Text('Rename output file'),
        content: TextField(
          controller: renameController,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Enter a custom file name',
          ),
          onSubmitted: (value) => Get.back(result: value),
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: null),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Get.back(result: renameController.text.trim()),
            child: const Text('Use Name'),
          ),
        ],
      ),
      barrierDismissible: true,
    );
  }

  _ExistingVideoMatch? _findExistingVideo(String url) {
    final normalized = _normalizeUrlForDuplicateCheck(url);
    if (normalized.isEmpty) return null;

    for (final task in downloadQueue) {
      if (_normalizeUrlForDuplicateCheck(task.url) == normalized) {
        return _ExistingVideoMatch(
          source: _ExistingVideoSource.queue,
          task: task,
        );
      }
    }

    if (Get.isRegistered<HistoryController>()) {
      final historyController = Get.find<HistoryController>();
      for (final entry in historyController.historyList) {
        final historyUrl = (entry['url'] ?? '').toString();
        if (_normalizeUrlForDuplicateCheck(historyUrl) == normalized) {
          return _ExistingVideoMatch(
            source: _ExistingVideoSource.history,
            task: DownloadTask(
              id: const Uuid().v4(),
              url: historyUrl,
              filename: (entry['title'] ?? '').toString().trim().isEmpty
                  ? historyUrl
                  : (entry['title'] ?? '').toString(),
              channel: (entry['channel'] ?? '').toString().trim().isEmpty
                  ? null
                  : (entry['channel'] ?? '').toString(),
              thumbnail: (entry['thumbnail'] ?? '').toString().trim().isEmpty
                  ? null
                  : (entry['thumbnail'] ?? '').toString(),
              metadata: {
                'historyTitle': entry['title'],
                'historyQuality': entry['quality'],
                'historyFormat': entry['format'],
              },
            ),
          );
        }
      }
    }

    return null;
  }

  String _normalizeUrlForDuplicateCheck(String url) {
    final raw = url.trim();
    if (raw.isEmpty) return '';

    final parsed = Uri.tryParse(raw);
    if (parsed == null) return raw.toLowerCase();

    final host = parsed.host.toLowerCase();
    final scheme = parsed.scheme.isEmpty
        ? 'https'
        : parsed.scheme.toLowerCase();

    if (host.endsWith('youtu.be')) {
      final videoId = parsed.pathSegments.isNotEmpty
          ? parsed.pathSegments.first.trim()
          : '';
      if (videoId.isNotEmpty) {
        return 'https://www.youtube.com/watch?v=$videoId';
      }
    }

    if (host.contains('youtube.com')) {
      final segments = parsed.pathSegments
          .map((segment) => segment.trim())
          .toList();
      if (segments.isNotEmpty) {
        if (segments.first == 'shorts' && segments.length >= 2) {
          return 'https://www.youtube.com/watch?v=${segments[1]}';
        }
        if (segments.first == 'embed' && segments.length >= 2) {
          return 'https://www.youtube.com/watch?v=${segments[1]}';
        }
      }

      final videoId = parsed.queryParameters['v']?.trim() ?? '';
      if (videoId.isNotEmpty) {
        return 'https://www.youtube.com/watch?v=$videoId';
      }
    }

    final normalizedQuery = Map<String, String>.fromEntries(
      parsed.queryParameters.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key)),
    );
    final normalized = parsed.replace(
      scheme: scheme,
      host: host,
      queryParameters: normalizedQuery,
    );
    return normalized.toString().trimRight();
  }

  void _startDownload(DownloadTask task) {
    final settingsController = Get.isRegistered<SettingsController>()
        ? Get.find<SettingsController>()
        : null;
    final historyController = Get.isRegistered<HistoryController>()
        ? Get.find<HistoryController>()
        : null;

    final repository = _buildRepository(settingsController);
    _taskRepositories[task.id] = repository;

    final outputFolder =
        settingsController?.defaultLocation.value ??
        r'C:\Users\Public\Downloads\MediaTube';
    // Prefer per-task selected quality if present, otherwise use global setting
    final taskSelectedQuality = task.metadata?['selectedQuality'] as String?;
    final qualityLabel =
        (taskSelectedQuality != null && taskSelectedQuality.isNotEmpty)
        ? taskSelectedQuality
        : (settingsController?.quality.value ?? 'MediaTube');
    final qualityMode =
        settingsController?.videoQualityMode.value ??
        'Probing the video quality';
    final preferredCodec = settingsController?.codec.value ?? 'H.264 (Default)';
    final qualityFormat = _resolveQualityFormat(qualityLabel, qualityMode, preferredCodec);
    final extractAudio = qualityLabel == 'Audio Only';
    final outputNameOverride = task.metadata?['requestedOutputName'] as String?;
    final preferredFormat = settingsController?.format.value ?? 'MP4 (Most Compatible)';

    final sub = repository
        .executeDownload(
          task,
          outputFolder,
          qualityFormat,
          qualityLabel,
          extractAudio: extractAudio,
          singleVideoOnly: task.singleVideoOnly,
          outputNameOverride: outputNameOverride,
          preferredFormat: preferredFormat,
          preferredCodec: preferredCodec,
        )
        .listen(
          (updatedTask) {
            final index = downloadQueue.indexWhere(
              (t) => t.id == updatedTask.id,
            );
            if (index != -1) {
              if (_cancelRequestedTaskIds.contains(updatedTask.id)) {
                downloadQueue[index] = downloadQueue[index].copyWith(
                  status: DownloadStatus.cancelled,
                  speed: 'Cancelled',
                  eta: '--',
                );
                return;
              }

              downloadQueue[index] = updatedTask;

              if (updatedTask.status == DownloadStatus.done) {
                final meta = updatedTask.metadata ?? {};
                final format =
                    (meta['format'] as String?) ??
                    (updatedTask.filename.split('.').length > 1
                        ? updatedTask.filename.split('.').last
                        : '');
                final size = _resolveHistorySize(
                  meta,
                  outputFolder,
                  updatedTask.filename,
                );
                final quality =
                    (meta['actualQuality'] as String?) ??
                    (meta['quality'] as String?) ??
                    qualityLabel;
                final isAudio =
                    format.toLowerCase() == 'mp3' || quality == 'Audio Only';

                historyController?.addFinishedTask(
                  updatedTask.filename,
                  updatedTask.url,
                  format,
                  isAudio,
                  size,
                  updatedTask.channel,
                  updatedTask.thumbnail,
                  quality,
                );

                if (settingsController?.notifications.value ?? false) {
                  Get.snackbar('Download Complete', updatedTask.filename);
                }
              }
              if (updatedTask.status == DownloadStatus.error) {
                // Show user-facing error
                Get.snackbar(
                  'Download Failed',
                  updatedTask.errorDetails,
                  snackPosition: SnackPosition.BOTTOM,
                  backgroundColor: Colors.red.shade700,
                  colorText: Colors.white,
                );
              }
            }
          },
          onError: (err) {
            final index = downloadQueue.indexWhere((t) => t.id == task.id);
            if (index != -1) {
              if (_cancelRequestedTaskIds.contains(task.id)) {
                downloadQueue[index] = downloadQueue[index].copyWith(
                  status: DownloadStatus.cancelled,
                  speed: 'Cancelled',
                  eta: '--',
                );
                return;
              }
              downloadQueue[index] = downloadQueue[index].copyWith(
                status: DownloadStatus.error,
                errorDetails: err.toString(),
              );
            }
          },
          onDone: () {
            // Cleanup and schedule next pending tasks
            _activeDownloads.remove(task.id)?.cancel();
            _taskRepositories.remove(task.id);
            _cancelRequestedTaskIds.remove(task.id);
            _scheduleNext();
          },
        );

    _activeDownloads[task.id] = sub;
  }

  void _scheduleNext() {
    final settingsController = Get.isRegistered<SettingsController>()
        ? Get.find<SettingsController>()
        : null;
    final maxConcurrent =
        settingsController?.concurrentDownloads.value.toInt() ?? 3;

    while (_activeDownloads.length < maxConcurrent) {
      // Find the next pending task
      final pending = downloadQueue
          .where((t) => t.status == DownloadStatus.pending)
          .toList();
      if (pending.isEmpty) break;
      final next = pending.last; // FIFO: start the oldest pending

      // Mark as starting and begin download
      final idx = downloadQueue.indexWhere((t) => t.id == next.id);
      if (idx != -1) {
        downloadQueue[idx] = downloadQueue[idx].copyWith(
          status: DownloadStatus.downloading,
        );
      }
      _startDownload(next);
    }
  }

  Future<void> cancelAll() async {
    final settingsController = Get.isRegistered<SettingsController>()
        ? Get.find<SettingsController>()
        : null;
    final forceKillOnCancel =
        settingsController?.forceKillOnCancel.value ?? true;

    for (int i = 0; i < downloadQueue.length; i++) {
      final task = downloadQueue[i];
      if (task.status == DownloadStatus.downloading ||
          task.status == DownloadStatus.pending ||
          task.status == DownloadStatus.merging) {
        _cancelRequestedTaskIds.add(task.id);
        downloadQueue[i] = task.copyWith(
          status: DownloadStatus.cancelled,
          speed: 'Cancelled',
          eta: '--',
        );
      }
    }

    // Cancel all active subscriptions and repositories
    for (final sub in _activeDownloads.values) {
      try {
        sub.cancel();
      } catch (_) {}
    }
    _activeDownloads.clear();

    for (final repo in _taskRepositories.values) {
      try {
        await repo.cancelDownload(forceKill: forceKillOnCancel);
      } catch (_) {}
    }
    _taskRepositories.clear();
  }

  Future<void> cancelTask(String taskId) async {
    final settingsController = Get.isRegistered<SettingsController>()
        ? Get.find<SettingsController>()
        : null;
    final forceKillOnCancel =
        settingsController?.forceKillOnCancel.value ?? true;

    _cancelRequestedTaskIds.add(taskId);

    final sub = _activeDownloads[taskId];
    if (sub != null) {
      try {
        sub.cancel();
      } catch (_) {}
      _activeDownloads.remove(taskId);
    }

    final repo = _taskRepositories.remove(taskId);
    try {
      await repo?.cancelDownload(forceKill: forceKillOnCancel);
    } catch (_) {}

    final idx = downloadQueue.indexWhere((t) => t.id == taskId);
    if (idx != -1) {
      downloadQueue[idx] = downloadQueue[idx].copyWith(
        status: DownloadStatus.cancelled,
        speed: 'Cancelled',
        eta: '--',
      );
    }
    _scheduleNext();
  }

  void resumeTask(String taskId) {
    final idx = downloadQueue.indexWhere((t) => t.id == taskId);
    if (idx == -1) return;

    final task = downloadQueue[idx];
    if (task.status != DownloadStatus.cancelled &&
        task.status != DownloadStatus.error) {
      return;
    }

    _cancelRequestedTaskIds.remove(taskId);

    downloadQueue[idx] = task.copyWith(
      status: DownloadStatus.pending,
      errorDetails: '',
      speed: '--',
      eta: '--',
    );
    _scheduleNext();
  }

  void retryTask(String taskId) {
    final idx = downloadQueue.indexWhere((t) => t.id == taskId);
    if (idx == -1) return;

    final task = downloadQueue[idx];
    // Reset error state and increment retry count
    final newCount = task.retryCount + 1;
    _cancelRequestedTaskIds.remove(taskId);
    downloadQueue[idx] = task.copyWith(
      status: DownloadStatus.pending,
      errorDetails: '',
      retryCount: newCount,
      speed: '--',
      eta: '--',
    );

    // Exponential backoff before scheduling: min 60s
    final delaySeconds = (1 << (newCount - 1)) * 2; // 2,4,8,...
    final capped = delaySeconds > 60 ? 60 : delaySeconds;
    Future.delayed(Duration(seconds: capped), () {
      _scheduleNext();
    });
  }

  void removeTask(String taskId) {
    cancelTask(taskId);
    _cancelRequestedTaskIds.remove(taskId);
    downloadQueue.removeWhere((t) => t.id == taskId);
  }

  // --- Per-task utility methods ---
  void renameTask(String taskId, String newName) {
    final idx = downloadQueue.indexWhere((t) => t.id == taskId);
    if (idx == -1) return;
    downloadQueue[idx] = downloadQueue[idx].copyWith(filename: newName);
  }

  void changeTaskQuality(String taskId, String qualityLabel) {
    final idx = downloadQueue.indexWhere((t) => t.id == taskId);
    if (idx == -1) return;
    final existing = downloadQueue[idx];
    final meta = Map<String, dynamic>.from(existing.metadata ?? {});
    meta['selectedQuality'] = qualityLabel;
    downloadQueue[idx] = existing.copyWith(metadata: meta);
  }

  // Playlist selection state: map parent task id -> set of selected child ids
  final Map<String, Set<String>> _selectedPlaylistItems = {};

  void togglePlaylistItemSelection(String parentId, String childId) {
    final set = _selectedPlaylistItems.putIfAbsent(parentId, () => <String>{});
    if (set.contains(childId))
      set.remove(childId);
    else
      set.add(childId);
    // trigger reactivity by touching the parent task (no-op copy)
    final idx = downloadQueue.indexWhere((t) => t.id == parentId);
    if (idx != -1) {
      downloadQueue[idx] = downloadQueue[idx].copyWith();
    }
  }

  void selectAllPlaylistItems(String parentId, bool select) {
    final idx = downloadQueue.indexWhere((t) => t.id == parentId);
    if (idx == -1) return;
    final items = downloadQueue[idx].items ?? const <DownloadTask>[];
    if (select) {
      _selectedPlaylistItems[parentId] = items.map((e) => e.id).toSet();
    } else {
      _selectedPlaylistItems.remove(parentId);
    }
    downloadQueue[idx] = downloadQueue[idx].copyWith();
  }

  Set<String> selectedPlaylistItems(String parentId) {
    return _selectedPlaylistItems[parentId] ?? <String>{};
  }

  Future<void> queueSelectedPlaylistItems(String parentId) async {
    final idx = downloadQueue.indexWhere((t) => t.id == parentId);
    if (idx == -1) return;
    final parent = downloadQueue[idx];
    final items = parent.items ?? const <DownloadTask>[];
    final selected = _selectedPlaylistItems[parentId] ?? <String>{};
    if (selected.isEmpty) return;

    for (final child in items) {
      if (!selected.contains(child.id)) continue;
      final newTask = DownloadTask(
        id: const Uuid().v4(),
        url: child.url,
        filename: child.filename,
        status: DownloadStatus.pending,
        singleVideoOnly: true,
        channel: child.channel,
        thumbnail: child.thumbnail,
        metadata: child.metadata,
      );
      downloadQueue.insert(0, newTask);
    }

    // Clear selection after queueing
    _selectedPlaylistItems.remove(parentId);
    // Persist and try schedule
    _persistQueue();
    _scheduleNext();
  }

  Future<Map<String, int>> clearCancelledTasks({
    bool deleteFiles = false,
    Map<String, List<String>>? filesToDelete,
  }) async {
    final cancelledTasks = downloadQueue
        .where((t) => t.status == DownloadStatus.cancelled)
        .toList();

    int deletedFiles = 0;
    int deletedLogs = 0;

    if (deleteFiles && cancelledTasks.isNotEmpty) {
      final settingsController = Get.isRegistered<SettingsController>()
          ? Get.find<SettingsController>()
          : null;
      final outputFolder =
          settingsController?.defaultLocation.value ??
          r'C:\Users\Public\Downloads\MediaTube';

      if (filesToDelete != null && filesToDelete.isNotEmpty) {
        // delete only explicit paths provided
        for (final entry in filesToDelete.entries) {
          final paths = entry.value;
          for (final p in paths) {
            try {
              final f = File(p);
              if (await f.exists()) {
                await f.delete();
                if (p.endsWith('.log')) {
                  deletedLogs++;
                } else {
                  deletedFiles++;
                }
              }
            } catch (_) {}
          }
        }
      } else {
        for (final task in cancelledTasks) {
          final deleteResult = await _deleteTaskArtifacts(task, outputFolder);
          deletedFiles += deleteResult['files'] ?? 0;
          deletedLogs += deleteResult['logs'] ?? 0;
        }
      }
    }

    for (final task in cancelledTasks) {
      _cancelRequestedTaskIds.remove(task.id);
    }
    downloadQueue.removeWhere((t) => t.status == DownloadStatus.cancelled);

    return {
      'clearedTasks': cancelledTasks.length,
      'deletedFiles': deletedFiles,
      'deletedLogs': deletedLogs,
    };
  }

  /// Returns a preview map of cancelled tasks to their artifact file paths
  /// and their existence status. Keyed by task id.
  Future<Map<String, List<Map<String, dynamic>>>>
  previewCancelledTasksArtifacts(String outputFolder) async {
    final cancelledTasks = downloadQueue
        .where((t) => t.status == DownloadStatus.cancelled)
        .toList();

    final Map<String, List<Map<String, dynamic>>> preview = {};

    for (final task in cancelledTasks) {
      final list = <Map<String, dynamic>>[];

      final filenames = <String>{};
      void addFilename(String value) {
        final trimmed = value.trim();
        if (trimmed.isEmpty || trimmed == 'Resolving...') return;
        filenames.add(trimmed);
      }

      addFilename(task.filename);
      final items = task.items ?? const <DownloadTask>[];
      for (final item in items) addFilename(item.filename);

      for (final filename in filenames) {
        final exact = '$outputFolder\\$filename';
        final part = '$exact.part';
        final ytdl = '$exact.ytdl';
        list.add({
          'path': exact,
          'exists': await File(exact).exists(),
          'type': 'file',
        });
        list.add({
          'path': part,
          'exists': await File(part).exists(),
          'type': 'file',
        });
        list.add({
          'path': ytdl,
          'exists': await File(ytdl).exists(),
          'type': 'file',
        });
      }

      final logPath = task.logPath;
      if (logPath != null && logPath.isNotEmpty) {
        list.add({
          'path': logPath,
          'exists': await File(logPath).exists(),
          'type': 'log',
        });
      }

      preview[task.id] = list;
    }

    return preview;
  }

  Future<Map<String, int>> _deleteTaskArtifacts(
    DownloadTask task,
    String outputFolder,
  ) async {
    int filesDeleted = 0;
    int logsDeleted = 0;

    final filenames = <String>{};
    void addFilename(String value) {
      final trimmed = value.trim();
      if (trimmed.isEmpty || trimmed == 'Resolving...') return;
      filenames.add(trimmed);
    }

    addFilename(task.filename);
    final items = task.items ?? const <DownloadTask>[];
    for (final item in items) {
      addFilename(item.filename);
    }

    for (final filename in filenames) {
      final exactFile = File('$outputFolder\\$filename');
      if (await exactFile.exists()) {
        try {
          await exactFile.delete();
          filesDeleted++;
        } catch (_) {}
      }

      final partFile = File('$outputFolder\\$filename.part');
      if (await partFile.exists()) {
        try {
          await partFile.delete();
          filesDeleted++;
        } catch (_) {}
      }

      final ytdlFile = File('$outputFolder\\$filename.ytdl');
      if (await ytdlFile.exists()) {
        try {
          await ytdlFile.delete();
          filesDeleted++;
        } catch (_) {}
      }
    }

    final logPath = task.logPath;
    if (logPath != null && logPath.isNotEmpty) {
      final logFile = File(logPath);
      if (await logFile.exists()) {
        try {
          await logFile.delete();
          logsDeleted++;
        } catch (_) {}
      }
    }

    return {'files': filesDeleted, 'logs': logsDeleted};
  }

  void resumeAll() {
    for (var i = 0; i < downloadQueue.length; i++) {
      final task = downloadQueue[i];
      if (task.status == DownloadStatus.cancelled ||
          task.status == DownloadStatus.error) {
        _cancelRequestedTaskIds.remove(task.id);
        downloadQueue[i] = task.copyWith(
          status: DownloadStatus.pending,
          errorDetails: '',
          speed: '--',
          eta: '--',
        );
      }
    }
    _scheduleNext();
  }

  void moveTaskToTop(String taskId) {
    final idx = downloadQueue.indexWhere((t) => t.id == taskId);
    if (idx <= 0) return;
    final task = downloadQueue.removeAt(idx);
    downloadQueue.insert(0, task);
  }

  void moveTaskToBottom(String taskId) {
    final idx = downloadQueue.indexWhere((t) => t.id == taskId);
    if (idx == -1 || idx == downloadQueue.length - 1) return;
    final task = downloadQueue.removeAt(idx);
    downloadQueue.add(task);
  }

  void restartTask(String taskId) {
    final idx = downloadQueue.indexWhere((t) => t.id == taskId);
    if (idx == -1) return;

    cancelTask(taskId);
    final task = downloadQueue[idx];
    _cancelRequestedTaskIds.remove(taskId);
    downloadQueue[idx] = task.copyWith(
      status: DownloadStatus.pending,
      progress: 0.0,
      speed: '--',
      eta: '--',
      errorDetails: '',
      filename: 'Resolving...',
      items: task.singleVideoOnly ? task.items : const <DownloadTask>[],
    );
    _scheduleNext();
  }

  DownloadTask? findTaskById(String taskId) {
    for (final task in downloadQueue) {
      if (task.id == taskId) return task;
      final childItems = task.items;
      if (childItems != null) {
        for (final child in childItems) {
          if (child.id == taskId) return child;
        }
      }
    }
    return null;
  }

  void _autoDetectUrlMode(String url) {
    final kind = _detectUrlKind(url);
    if (kind == null) {
      detectedUrlKind.value = '';
      return;
    }

    detectedUrlKind.value = kind;
    final shouldBeSingle = kind != 'playlist';
    if (singleVideoOnly.value != shouldBeSingle) {
      singleVideoOnly.value = shouldBeSingle;
    }
  }

  String? _detectUrlKind(String url) {
    if (url.isEmpty) return null;
    final lower = url.toLowerCase();

    if (lower.contains('youtube.com/playlist?') ||
        lower.contains('music.youtube.com/playlist?') ||
        lower.contains('youtube.com/shorts/') ||
        lower.contains('youtu.be/')) {
      if (lower.contains('playlist?') || lower.contains('list=')) {
        return 'playlist';
      }
      return 'single';
    }

    final parsed = Uri.tryParse(url);
    if (parsed == null) return null;

    final hasList = parsed.queryParameters.containsKey('list');
    final hasVideo =
        parsed.queryParameters.containsKey('v') ||
        lower.contains('/watch') ||
        lower.contains('/shorts/');

    if (hasList && !hasVideo) return 'playlist';
    if (hasList && hasVideo) return 'playlist';
    if (hasVideo) return 'single';
    return null;
  }

  void _persistQueue() {
    if (!persistenceEnabled) return;
    try {
      final box = GetStorage();
      final serialized = downloadQueue.map((t) => t.toJson()).toList();
      box.write('downloadQueue', serialized);
    } catch (_) {}
  }

  Future<void> openFolderForTask(String taskId) async {
    final idx = downloadQueue.indexWhere((t) => t.id == taskId);
    if (idx == -1) return;
    final task = downloadQueue[idx];
    final filename = task.filename;
    if (filename.isEmpty || filename == 'Resolving...') return;

    final settingsController = Get.isRegistered<SettingsController>()
        ? Get.find<SettingsController>()
        : null;
    final folder =
        settingsController?.defaultLocation.value ??
        r'C:\Users\Public\Downloads\MediaTube';
    final filePath = '$folder\\$filename';

    try {
      if (Platform.isWindows) {
        await Process.start('explorer', ["/select,", filePath]);
      } else if (Platform.isMacOS) {
        await Process.start('open', ['-R', filePath]);
      } else {
        await Process.start('xdg-open', [folder]);
      }
    } catch (_) {}
  }

  @override
  void onClose() {
    cancelAll();
    urlController.dispose();
    super.onClose();
  }

  DownloadRepositoryImpl _buildRepository([SettingsController? settings]) {
    final customYtDlp = settings?.customYtDlp.value.trim() ?? '';
    final customFfmpeg = settings?.customFfmpeg.value.trim() ?? '';
    final ytDlpPath = customYtDlp.isNotEmpty
        ? customYtDlp
        : BinaryLocator.ytDlpPath;
    final ffmpegPath = customFfmpeg.isNotEmpty
        ? customFfmpeg
        : BinaryLocator.ffmpegPath;

    return DownloadRepositoryImpl(
      YtDlpDatasource(ytDlpPath: ytDlpPath, ffmpegPath: ffmpegPath),
    );
  }

  String _resolveQualityFormat(String qualityLabel, String qualityMode, String codecPreference) {
    final probing = qualityMode == 'Probing the video quality';

    // Parse the codec filter tag
    String codecFilter = '';
    final cp = codecPreference.toLowerCase();
    if (cp.contains('264')) {
      codecFilter = '[vcodec*=avc]'; // H.264
    } else if (cp.contains('265') || cp.contains('hevc')) {
      codecFilter = '[vcodec*=hev]'; // H.265
    } else if (cp.contains('av1')) {
      codecFilter = '[vcodec*=av01]'; // AV1
    }

    String baseFormat = 'bestvideo+bestaudio/best';
    switch (qualityLabel) {
      case 'Best Available (4K/8K)':
        baseFormat = probing
            ? 'bestvideo+bestaudio/best'
            : 'bestvideo[height<=4320]+bestaudio/best[height<=4320]';
        break;
      case '1080p Premium':
        baseFormat = probing
            ? 'bestvideo+bestaudio/best'
            : 'bestvideo[height<=1080]+bestaudio/best[height<=1080]';
        break;
      case '720p Standard':
        baseFormat = probing
            ? 'bestvideo+bestaudio/best'
            : 'bestvideo[height<=720]+bestaudio/best[height<=720]';
        break;
      case 'Audio Only':
        return 'bestaudio/best';
      default:
        baseFormat = probing
            ? 'bestvideo+bestaudio/best'
            : 'bestvideo+bestaudio/best';
    }

    if (codecFilter.isEmpty) {
      return baseFormat;
    }

    // Prepend preferred codec option with fallback to baseFormat
    if (baseFormat.startsWith('bestvideo')) {
      final slashIdx = baseFormat.indexOf('/');
      final videoAudioPart = slashIdx != -1 ? baseFormat.substring(0, slashIdx) : baseFormat;
      final videoPartEnd = videoAudioPart.indexOf('+bestaudio');
      if (videoPartEnd != -1) {
        final videoPart = videoAudioPart.substring(0, videoPartEnd);
        final preferredPart = '$videoPart$codecFilter+bestaudio';
        return '$preferredPart/$baseFormat';
      }
    }

    return baseFormat;
  }

  String _resolveHistorySize(
    Map<String, dynamic> metadata,
    String outputFolder,
    String filename,
  ) {
    final existing = (metadata['size'] as String?)?.trim() ?? '';
    if (existing.isNotEmpty && existing != '--' && existing != '—') {
      return existing;
    }

    if (filename.trim().isNotEmpty) {
      try {
        final fullPath = p.join(outputFolder, filename);
        final file = File(fullPath);
        if (file.existsSync()) {
          return _formatBytes(file.lengthSync());
        }
      } catch (_) {}
    }

    return '--';
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';

    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var value = bytes.toDouble();
    var index = 0;

    while (value >= 1024 && index < units.length - 1) {
      value /= 1024;
      index++;
    }

    final precision = value >= 100 ? 0 : (value >= 10 ? 1 : 2);
    return '${value.toStringAsFixed(precision)} ${units[index]}';
  }
}

enum _ExistingVideoSource { queue, history }

class _ExistingVideoMatch {
  final _ExistingVideoSource source;
  final DownloadTask task;

  const _ExistingVideoMatch({required this.source, required this.task});
}
