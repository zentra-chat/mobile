import 'package:flutter/material.dart';

import '../config/theme.dart';
import '../data/images/disk_image.dart';
import '../data/models/index.dart';
import '../utils/format.dart';
import '../utils/links.dart';
import 'attachment_viewer.dart';
import 'avatar.dart';

/// The card the web client shows for a URL found in a message. Tapping it
/// opens the link.
class LinkPreviewCard extends StatelessWidget {
  const LinkPreviewCard({
    super.key,
    required this.preview,
    required this.onTap,
  });

  final LinkPreview preview;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final imageUrl = preview.imageUrl;

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 360),
          decoration: BoxDecoration(
            color: ZentraColors.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: ZentraColors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (imageUrl != null && imageUrl.isNotEmpty)
                RemoteImage(
                  url: imageUrl,
                  fit: BoxFit.cover,
                  fallback: const SizedBox(height: 120),
                ),
              Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (preview.siteName case final site? when site.isNotEmpty)
                      Text(
                        site,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: ZentraColors.textMuted,
                        ),
                      ),
                    if (preview.title case final title? when title.isNotEmpty)
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    if (preview.description case final text?
                        when text.isNotEmpty)
                      Text(
                        text,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    const SizedBox(height: 4),
                    Text(
                      preview.url,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: ZentraColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// File, image, video and audio attachments on a message.
///
/// Images render inline from their thumbnail and open full screen on tap.
/// Everything else is a chip that hands the presigned URL to the system, since
/// playing media or opening documents is the platform's job.
class AttachmentTile extends StatelessWidget {
  const AttachmentTile({super.key, required this.attachment});

  final Attachment attachment;

  @override
  Widget build(BuildContext context) {
    final contentType = attachment.contentType ?? '';
    if (contentType.startsWith('image/')) return _image(context);
    if (contentType.startsWith('video/')) {
      return _file(
        context,
        icon: Icons.play_circle_outline,
        kind: 'Video',
      );
    }
    if (contentType.startsWith('audio/')) {
      return _file(context, icon: Icons.graphic_eq, kind: 'Audio');
    }
    return _file(context, icon: Icons.insert_drive_file_outlined);
  }

  Widget _image(BuildContext context) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final source = attachment.thumbnailUrl ?? attachment.url;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: GestureDetector(
        onTap: () => showAttachmentViewer(context, attachment),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320, maxHeight: 260),
            child: Image(
              // Decode near the on-screen width; the height follows the
              // aspect ratio and is capped by the constraints.
              image: ResizeImage(DiskImage(source), width: (320 * ratio).round()),
              fit: BoxFit.contain,
              frameBuilder: (context, child, frame, loadedSync) {
                if (loadedSync || frame != null) return child;
                return const SizedBox(
                  width: 200,
                  height: 140,
                  child: Center(
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: ZentraColors.textMuted,
                      ),
                    ),
                  ),
                );
              },
              errorBuilder: (context, _, _) => _file(
                context,
                icon: Icons.broken_image_outlined,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _file(
    BuildContext context, {
    required IconData icon,
    String? kind,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: InkWell(
        onTap: () => openExternalLink(context, attachment.url),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 320),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: ZentraColors.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: ZentraColors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 22, color: ZentraColors.textMuted),
              const SizedBox(width: 8),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      attachment.filename,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: ZentraColors.textPrimary,
                      ),
                    ),
                    Text(
                      [
                        ?kind,
                        formatFileSize(attachment.size),
                      ].join(' · '),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: ZentraColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.download_outlined,
                size: 16,
                color: ZentraColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
