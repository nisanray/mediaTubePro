import 'package:flutter/material.dart';

class DeletePreviewDialog extends StatefulWidget {
  final Map<String, List<Map<String, dynamic>>> preview;
  final Map<String, String>? titles; // optional map of taskId->display title

  const DeletePreviewDialog({super.key, required this.preview, this.titles});

  @override
  State<DeletePreviewDialog> createState() => _DeletePreviewDialogState();
}

class _DeletePreviewDialogState extends State<DeletePreviewDialog> {
  // Map taskId -> set of selected path strings
  final Map<String, Set<String>> _selected = {};

  @override
  void initState() {
    super.initState();
    // default: select only existing files
    widget.preview.forEach((taskId, list) {
      final set = <String>{};
      for (final it in list) {
        final path = it['path']?.toString() ?? '';
        final exists = it['exists'] == true;
        if (exists) set.add(path);
      }
      _selected[taskId] = set;
    });
  }

  bool _allSelectedFor(String taskId) {
    final list = widget.preview[taskId] ?? [];
    final paths = list
        .map((it) => it['path']?.toString() ?? '')
        .where((p) => p.isNotEmpty)
        .toList();
    final selected = _selected[taskId] ?? <String>{};
    return paths.isNotEmpty && selected.length == paths.length;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Files to be deleted'),
      content: SizedBox(
        width: 640,
        height: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: widget.preview.entries.map((entry) {
              final taskId = entry.key;
              final list = entry.value;
              final title = widget.titles?[taskId] ?? taskId;
              return Padding(
                padding: const EdgeInsets.only(bottom: 12.0),
                child: ExpansionTile(
                  title: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(child: Text(title)),
                      TextButton(
                        onPressed: () {
                          setState(() {
                            final allPaths = list
                                .map((it) => it['path']?.toString() ?? '')
                                .where((p) => p.isNotEmpty)
                                .toList();
                            if (_allSelectedFor(taskId)) {
                              _selected[taskId] = <String>{};
                            } else {
                              _selected[taskId] = allPaths.toSet();
                            }
                          });
                        },
                        child: Text(
                          _allSelectedFor(taskId)
                              ? 'Unselect all'
                              : 'Select all',
                        ),
                      ),
                    ],
                  ),
                  children: list.map((it) {
                    final exists = it['exists'] == true;
                    final path = it['path']?.toString() ?? '';
                    final selectedSet = _selected[taskId] ?? <String>{};
                    final selected = selectedSet.contains(path);
                    return CheckboxListTile(
                      dense: true,
                      value: selected,
                      onChanged: exists
                          ? (v) {
                              setState(() {
                                if (v == true) {
                                  selectedSet.add(path);
                                } else {
                                  selectedSet.remove(path);
                                }
                                _selected[taskId] = selectedSet;
                              });
                            }
                          : null,
                      title: Text(
                        path,
                        style: TextStyle(
                          color: exists ? Colors.black : Colors.grey,
                          fontSize: 12,
                        ),
                      ),
                      secondary: Icon(
                        exists ? Icons.check_circle : Icons.remove_circle,
                        color: exists ? Colors.green : Colors.grey,
                        size: 18,
                      ),
                    );
                  }).toList(),
                ),
              );
            }).toList(),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, null),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, 'queue_only'),
          child: const Text('Queue only'),
        ),
        ElevatedButton(
          onPressed: () {
            // build map of taskId -> list of selected paths
            final Map<String, List<String>> result = {};
            _selected.forEach((k, v) {
              if (v.isNotEmpty) result[k] = v.toList();
            });
            Navigator.pop(context, result);
          },
          child: const Text('Delete selected files'),
        ),
      ],
    );
  }
}
