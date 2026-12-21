import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:mime/mime.dart';

import '../config/theme.dart';
import '../data/models/index.dart';
import '../utils/format.dart';

/// Uploads one picked file and returns the stored attachment id.
typedef AttachmentUploader = Future<String> Function(File file);

/// The message input, shared by channel and direct message screens. Owns the
/// reply and edit banners and the pending attachment list so the caller only
/// deals with sending.
class MessageComposer extends StatefulWidget {
  const MessageComposer({
    super.key,
    required this.onSend,
    this.onTyping,
    this.typingNames = const [],
    this.replyTo,
    this.onCancelReply,
    this.editing,
    this.onCancelEdit,
    this.uploadAttachment,
    this.hintText = 'Message',
    this.autofocus = false,
  });

  /// Called with the trimmed text, the ids of the uploaded attachments and
  /// whichever of reply or edit applies. Returning false keeps the text and
  /// attachments in the composer so the user can retry.
  final Future<bool> Function(
    String content, {
    String? replyToId,
    Message? editing,
    List<String>? attachmentIds,
  })
  onSend;
  final VoidCallback? onTyping;

  /// Names of people typing in this stream. Rendered inside the composer's own
  /// background so it cannot read as a separate box above the input.
  final List<String> typingNames;

  final ReplyTarget? replyTo;
  final VoidCallback? onCancelReply;

  /// Content being edited, when the composer is in edit mode.
  final Message? editing;
  final VoidCallback? onCancelEdit;

  /// Uploads a file for this stream. Attaching is hidden when null.
  final AttachmentUploader? uploadAttachment;

  final String hintText;
  final bool autofocus;

  @override
  State<MessageComposer> createState() => _MessageComposerState();
}

class _PendingAttachment {
  const _PendingAttachment({
    required this.file,
    required this.name,
    required this.size,
  });

  final File file;
  final String name;
  final int size;

  String? get mimeType => lookupMimeType(name);

  bool get isImage => mimeType?.startsWith('image/') ?? false;
}

class _MessageComposerState extends State<MessageComposer> {
  static const _maxAttachments = 10;
  static const _maxFileSize = 50 * 1024 * 1024;

  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  final List<_PendingAttachment> _attachments = [];
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    if (widget.editing != null) {
      _controller.text = widget.editing?.content ?? '';
    }
  }

  @override
  void didUpdateWidget(MessageComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final editing = widget.editing;
    if (editing == null) {
      if (oldWidget.editing != null) _controller.clear();
      return;
    }
    if (oldWidget.editing?.id != editing.id) {
      // Editing only changes the text, so anything pending would be lost.
      _attachments.clear();
      _controller
        ..text = editing.content ?? ''
        ..selection = TextSelection.collapsed(offset: _controller.text.length);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  bool get _canSend =>
      !_sending &&
      (_controller.text.trim().isNotEmpty || _attachments.isNotEmpty);

  Future<void> _pickAttachments() async {
    final type = await showModalBottomSheet<FileType>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.image_outlined),
              title: const Text('Photo'),
              onTap: () => Navigator.of(sheetContext).pop(FileType.image),
            ),
            ListTile(
              leading: const Icon(Icons.insert_drive_file_outlined),
              title: const Text('File'),
              onTap: () => Navigator.of(sheetContext).pop(FileType.any),
            ),
          ],
        ),
      ),
    );
    if (type == null || !mounted) return;

    final List<PlatformFile> picked;
    try {
      picked = await FilePicker.pickFiles(type: type);
    } catch (e) {
      _notify('Could not open the file picker: $e');
      return;
    }

    final oversized = <String>[];
    final unavailable = <String>[];
    var added = 0;

    for (final file in picked) {
      if (_attachments.length >= _maxAttachments) {
        _notify('You can attach up to $_maxAttachments files');
        break;
      }
      final path = file.path;
      final size = await file.length();
      if (path == null || size == null) {
        unavailable.add(file.name);
        continue;
      }
      if (size > _maxFileSize) {
        oversized.add(file.name);
        continue;
      }
      _attachments.add(
        _PendingAttachment(file: File(path), name: file.name, size: size),
      );
      added++;
    }

    if (oversized.isNotEmpty) {
      _notify('${oversized.join(', ')} over the 50MB limit');
    }
    if (unavailable.isNotEmpty) {
      _notify('${unavailable.join(', ')} could not be read');
    }
    if (added > 0 && mounted) setState(() {});
  }

  void _removeAttachment(int index) {
    setState(() => _attachments.removeAt(index));
  }

  Future<void> _submit() async {
    if (!_canSend) return;
    final text = _controller.text.trim();
    final editing = widget.editing;
    final pending = editing == null
        ? List<_PendingAttachment>.of(_attachments)
        : const <_PendingAttachment>[];
    final uploader = widget.uploadAttachment;
    if (pending.isNotEmpty && uploader == null) return;

    setState(() => _sending = true);
    try {
      final ids = <String>[];
      for (final item in pending) {
        ids.add(await uploader!(item.file));
      }
      final sent = await widget.onSend(
        text,
        replyToId: editing == null ? widget.replyTo?.id : null,
        editing: editing,
        attachmentIds: ids,
      );
      if (!sent) return;
      _controller.clear();
      if (mounted) setState(() => _attachments.clear());
    } catch (e) {
      _notify('Could not send the attachment: $e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final keyboardHeight = MediaQuery.viewInsetsOf(context).bottom;
    final safeBottom = MediaQuery.viewPaddingOf(context).bottom;

    return Container(
      decoration: const BoxDecoration(
        color: ZentraColors.backgroundSecondary,
        border: Border(top: BorderSide(color: ZentraColors.border)),
      ),
      // With the keyboard closed the bottom of the screen is the gesture
      // bar or the system buttons, so the input has to clear it. Once the
      // keyboard is up it already sits above it.
      padding: EdgeInsets.fromLTRB(
        12,
        8,
        12,
        keyboardHeight > 0 ? 8 : safeBottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.typingNames.isNotEmpty) ...[
            _TypingLine(names: widget.typingNames),
            const SizedBox(height: 4),
          ],
          if (widget.editing != null)
            _Banner(
              label: 'Editing message',
              detail: widget.editing!.author.effectiveName,
              onClose: widget.onCancelEdit,
            )
          else if (widget.replyTo != null)
            _Banner(
              label: 'Replying to',
              detail: widget.replyTo!.authorName,
              preview: widget.replyTo!.preview,
              onClose: widget.onCancelReply,
            ),
          if (_attachments.isNotEmpty) _previews(),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (widget.uploadAttachment != null && widget.editing == null)
                IconButton(
                  onPressed: _sending ? null : _pickAttachments,
                  icon: const Icon(Icons.add, size: 22),
                  tooltip: 'Attach file',
                  visualDensity: VisualDensity.compact,
                ),
              Expanded(
                child: TextField(
                  controller: _controller,
                  focusNode: _focusNode,
                  autofocus: widget.autofocus,
                  minLines: 1,
                  maxLines: 6,
                  keyboardType: TextInputType.multiline,
                  style: const TextStyle(fontSize: 15),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    hintText: widget.editing != null
                        ? 'Edit message'
                        : widget.hintText,
                  ),
                  onChanged: (_) {
                    widget.onTyping?.call();
                    setState(() {});
                  },
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _canSend ? _submit : null,
                style: IconButton.styleFrom(
                  backgroundColor: ZentraColors.primary,
                  foregroundColor: ZentraColors.onBright,
                  disabledBackgroundColor: ZentraColors.surfaceHover,
                  disabledForegroundColor: ZentraColors.textMuted,
                ),
                icon: _sending
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: ZentraColors.textMuted,
                        ),
                      )
                    : const Icon(Icons.send, size: 18),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _previews() {
    return SizedBox(
      height: 72,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(bottom: 8),
        itemCount: _attachments.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final attachment = _attachments[index];
          return _AttachmentPreview(
            attachment: attachment,
            onRemove: _sending ? null : () => _removeAttachment(index),
          );
        },
      ),
    );
  }
}

class _AttachmentPreview extends StatelessWidget {
  const _AttachmentPreview({required this.attachment, this.onRemove});

  final _PendingAttachment attachment;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 64,
      height: 64,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: attachment.isImage
                  ? Image.file(
                      attachment.file,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => _placeholder(),
                    )
                  : _placeholder(),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              decoration: const BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(8),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    attachment.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 9, color: Colors.white),
                  ),
                  Text(
                    formatFileSize(attachment.size),
                    style: const TextStyle(fontSize: 8, color: Colors.white70),
                  ),
                ],
              ),
            ),
          ),
          if (onRemove != null)
            Positioned(
              top: 2,
              right: 2,
              child: GestureDetector(
                onTap: onRemove,
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: const BoxDecoration(
                    color: ZentraColors.danger,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.close, size: 12, color: Colors.white),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _placeholder() {
    return Container(
      color: ZentraColors.surfaceHover,
      alignment: Alignment.center,
      padding: const EdgeInsets.only(bottom: 18),
      child: const Icon(
        Icons.attach_file,
        size: 18,
        color: ZentraColors.textMuted,
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.label,
    required this.detail,
    this.preview,
    this.onClose,
  });

  final String label;
  final String detail;
  final String? preview;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Container(
            width: 2,
            height: 32,
            margin: const EdgeInsets.only(right: 10),
            color: ZentraColors.primary,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: ZentraColors.textMuted,
                  ),
                ),
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: ZentraColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (preview != null)
                  Text(
                    preview!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: ZentraColors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
          if (onClose != null)
            IconButton(
              onPressed: onClose,
              icon: const Icon(Icons.close, size: 18),
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
    );
  }
}

/// Typing row inside the composer. Only rendered while somebody is typing, so
/// it costs no space the rest of the time.
class _TypingLine extends StatelessWidget {
  const _TypingLine({required this.names});

  final List<String> names;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 16,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          _label(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, color: ZentraColors.textMuted),
        ),
      ),
    );
  }

  String _label() {
    if (names.length == 1) return '${names.first} is typing...';
    if (names.length == 2) return '${names[0]} and ${names[1]} are typing...';
    return 'Several people are typing...';
  }
}
