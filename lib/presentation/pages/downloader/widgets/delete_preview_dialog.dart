import 'package:flutter/material.dart';
import 'package:get/get.dart';

class DeletePreviewDialog extends StatelessWidget {
  final Map<String, List<Map<String, dynamic>>> preview;
  final Map<String, String>? titles; // optional map of taskId->display title

  const DeletePreviewDialog({super.key, required this.preview, this.titles});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Files to be deleted'),
      content: SizedBox(
        width: 640,
        height: 360,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: preview.entries.map((entry) {
              final taskId = entry.key;
              final list = entry.value;
              final title = titles?[taskId] ?? taskId;
              return Padding(
                padding: const EdgeInsets.only(bottom: 12.0),
                child: ExpansionTile(
                  title: Text(title),
                  children: list.map((it) {
                    final exists = it['exists'] == true;
                    final path = it['path']?.toString() ?? '';
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        exists ? Icons.check_circle : Icons.remove_circle,
                        color: exists ? Colors.green : Colors.grey,
                        size: 18,
                      ),
                      title: Text(
                        path,
                        style: TextStyle(
                          color: exists ? Colors.black : Colors.grey,
                          fontSize: 12,
                        ),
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
          onPressed: () => Navigator.pop(context, 'delete_files'),
          child: const Text('Delete listed files'),
        ),
      ],
    );
  }
}
