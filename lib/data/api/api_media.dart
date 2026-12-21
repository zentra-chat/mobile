import 'dart:io';

import 'package:dio/dio.dart';

import '../models/index.dart';
import 'api_client_base.dart';

/// Attachment uploads for channel and direct messages. The returned
/// attachment's id is what a message send request references.
extension MediaApi on ApiClient {
  Future<Attachment> uploadAttachment(File file, String channelId) {
    return _upload('/media/attachments', file, 'channelId', channelId);
  }

  Future<Attachment> uploadDmAttachment(
    File file,
    String conversationId,
  ) {
    return _upload(
      '/media/attachments/dm',
      file,
      'conversationId',
      conversationId,
    );
  }

  Future<Attachment> _upload(
    String path,
    File file,
    String field,
    String value,
  ) async {
    final filename = file.uri.pathSegments.last;
    final form = FormData.fromMap({
      field: value,
      'file': await MultipartFile.fromFile(file.path, filename: filename),
    });
    final data = await requestPost<dynamic>(
      path,
      body: form,
      fromJsonT: (json) => json,
    );
    final wrapped = ApiResponse<Attachment>.fromJson(
      data as Map<String, dynamic>,
      (json) => Attachment.fromJson(json as Map<String, dynamic>),
    );
    return wrapped.data;
  }
}
