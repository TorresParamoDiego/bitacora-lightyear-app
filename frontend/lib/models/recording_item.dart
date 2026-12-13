class RecordingItem {
  final String id;
  final String? originalFilename;
  final String? transcript;
  final String? createdAt;
  final int? durationSeconds;
  final bool deletionPending;
  final bool isTextNote;

  RecordingItem({
    required this.id,
    this.originalFilename,
    this.transcript,
    this.createdAt,
    this.durationSeconds,
    this.deletionPending = false,
    this.isTextNote = false,
  });

  factory RecordingItem.fromJson(Map<String, dynamic> json) {
    return RecordingItem(
      id: json['id'].toString(),
      originalFilename: json['original_filename']?.toString(),
      transcript: json['transcript']?.toString(),
      createdAt: json['created_at']?.toString(),
      isTextNote: json['source_kind'] == 'text',
      deletionPending: json['deletion_pending'] == true,
      durationSeconds: (json['duration_seconds'] as num?)?.toInt(),
    );
  }
}