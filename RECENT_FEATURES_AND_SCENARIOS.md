# Recent Features & Scenarios (Latest Work)

This document summarizes the features and runtime scenarios implemented in the latest set of changes.

## 1) Playlist Details & Tracking

### Implemented features
- Playlist child-item tracking during active download parsing.
- Playlist item UI rendering with per-item status/progress in details view.
- Better playlist progress propagation from yt-dlp output to task item list.

### Covered scenarios
- **Playlist JSON lines received** -> child item is created/updated.
- **Destination/filename resolved** -> active playlist child gets final/decorated name.
- **Progress updates arrive** -> active child and parent task progress are updated.
- **Merge phase starts** -> active child and parent move to merging state.
- **Playlist finishes** -> remaining child items are marked done.

---

## 2) URL Type Detection & Queue Add Behavior

### Implemented features
- Auto-detect URL type (single vs playlist) on add.
- Persist detection metadata in task JSON (`metadata.linkDetection`).
- Per-add mode override (Auto / Force single / Force playlist).
- Unknown-link fallback prompt asking user to choose single or playlist.

### Covered scenarios
- **Known single-video URL** -> queue item uses single mode.
- **Known playlist URL** -> queue item uses playlist mode.
- **Ambiguous URL** -> prompt asks user for mode.
- **User override selected** -> override wins over auto-detection.

---

## 3) Queue Controls & Lifecycle Actions

### Implemented features
- Expanded per-task controls: cancel/resume/retry/restart/remove and ordering operations.
- Clear cancelled tasks with two modes:
  - Queue-only cleanup.
  - Queue cleanup + delete related files/logs.
- Logs dialog support via per-task log file path.

### Covered scenarios
- **Cancel task during any non-final state** -> task becomes cancelled.
- **Resume cancelled/error task** -> task returns to pending and gets rescheduled.
- **Retry failed task** -> retry count increments and backoff scheduling applies.
- **Clear cancelled (queue-only)** -> removes queue entries only.
- **Clear cancelled (delete-files)** -> removes queue entries + artifacts/logs if present.

---

## 4) Playlist Filename and Detail Behavior

### Implemented features
- Playlist downloads preserve quality names in saved output filenames.
- Double tapping a downloading playlist should expose all playlist items and their details.
- Download-screen operations should match the core 1DM Android app flow.
- Existing video checks are part of the intended queueing flow, with 1DM-style options.

### Covered scenarios
- **Playlist download in progress** -> double tap opens the full item list and details.
- **Quality-specific playlist download** -> saved filenames include the chosen quality name.
- **Existing video detected before queueing** -> user can choose among 1DM-style conflict options.

---

## 5) Process Cancellation Safety (yt-dlp/ffmpeg)

### Implemented features
- Avoid accidental process kill on normal completion path.
- Explicit process-tree kill path for forced cancel behavior.
- Windows cancellation path using `taskkill /PID <pid> /T /F` for parent+children.

### Covered scenarios
- **Normal completion** -> process is not force-killed from `finally`.
- **User cancel with force-kill enabled** -> yt-dlp + child ffmpeg are terminated immediately.
- **Late stream updates after cancel** -> cancellation guard prevents UI state overwrite.

---

## 6) New Setting: Cancel Kill Mode

### Implemented features
- New persisted setting: `forceKillOnCancel` (default: `true`).
- New Settings UI toggle: **Force Kill on Cancel**.
- Cancel flow now reads setting and applies behavior at repository/datasource layers.

### Behavior matrix
- **Force Kill ON**
  - Cancel uses process-tree termination.
  - On Windows: `taskkill /T /F` kills yt-dlp and child processes.
- **Force Kill OFF**
  - Cancel terminates only the main process (no forced process-tree kill).

### Covered scenarios
- **Cancel All** respects the toggle.
- **Cancel Single Task** respects the toggle.
- **Reset Defaults** restores `forceKillOnCancel = true`.
- **App restart** keeps selected toggle state via storage.

---

## 8) Dynamic Theme Mode & Graphite Support

### Implemented features
- Refactored `AppColors` from static constants to dynamic color getters based on system theme.
- Updated `main.dart` and `AppTheme` to bind both Light and Dark themes reactively.
- Cleared invalid static `const` references across widgets (`main_layout.dart`, `downloader_page.dart`, `history_page.dart`) to support dynamic color lookups.

### Covered scenarios
- **Theme switch trigger** -> all screens immediately adapt to Graphite Dark Mode or Aqua Light Mode.
- **Test execution** -> all widget tests run without static const evaluation errors.

---

## 9) Live Thumbnail Preview Rendering

### Implemented features
- Embedded video and playlist child thumbnail network image rendering.
- Integrated `_buildThumbnail` helper in `PlaylistItemTile` and `_buildRowThumbnail` in `downloader_page.dart`.
- Responsive layout constraints for compact viewports to avoid RenderFlex overflows on narrower widths (width < 650px).

### Covered scenarios
- **Valid thumbnail URL found** -> network image displays.
- **Invalid URL or missing thumbnail** -> falls back to audio/video default icons.
- **Narrow screens (width < 650px)** -> progress indicator and speed shift inline; no layout overflows occur.

---

## 10) Help & Documentation Redesign

### Implemented features
- Completely redesigned the Help & Documentation dialog in `main_layout.dart`.
- Included scrollable lists of current implemented features and upcoming roadmap features.
- Styled using private helper `_buildFeatureItem` for visual clarity.

### Covered scenarios
- **Help icon clicked** -> dialog loads lists of current vs upcoming features.

---

## 11) Validation Snapshot

- All analyzer and compiler checks successfully completed.
- Full test suite execution (`flutter test`) passes with all 9 tests passing.

