import 'package:flutter/material.dart';

import '../config/theme.dart';
import '../data/images/disk_image.dart';
import '../data/models/index.dart';
import '../utils/links.dart';

/// Opens an image attachment full screen, where it can be pinched to zoom.
Future<void> showAttachmentViewer(
  BuildContext context,
  Attachment attachment,
) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => AttachmentViewer(attachment: attachment),
    ),
  );
}

class AttachmentViewer extends StatelessWidget {
  const AttachmentViewer({super.key, required this.attachment});

  final Attachment attachment;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Text(
          attachment.filename,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15),
        ),
        actions: [
          IconButton(
            onPressed: () => openExternalLink(context, attachment.url),
            icon: const Icon(Icons.open_in_new, size: 20),
            tooltip: 'Open in browser',
          ),
        ],
      ),
      body: InteractiveViewer(
        minScale: 0.5,
        maxScale: 6,
        child: Center(
          child: Image(
            image: DiskImage(attachment.url),
            fit: BoxFit.contain,
            loadingBuilder: (context, child, progress) {
              if (progress == null) return child;
              return const Center(
                child: CircularProgressIndicator(
                  color: ZentraColors.primary,
                  strokeWidth: 2,
                ),
              );
            },
            errorBuilder: (_, _, _) => const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'The image could not be loaded.',
                style: TextStyle(color: ZentraColors.textMuted),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
