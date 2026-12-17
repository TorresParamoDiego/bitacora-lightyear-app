class ActivityItem {
  final String id;
  final String? recordingId;
  final String type;
  final String title;
  final String? description;
  final String? priority;
  final String? itemDate;
  final String? itemTime;
  final String? status;
  final String? sourceExcerpt; // Agrega esta línea
  final List<int>? notificationOffsets;
  ActivityItem({
    required this.id,
    this.recordingId,
    required this.type,
    required this.title,
    this.description,
    this.priority,
    this.itemDate,
    this.itemTime,
    this.status,
    this.sourceExcerpt, // Agrega esta línea
    this.notificationOffsets,
  });

  factory ActivityItem.fromJson(Map<String, dynamic> json) {
    return ActivityItem(
      recordingId: json['recording_id']?.toString(),
      id: (json['id'] ?? '').toString(),
      type: (json['type'] ?? 'task').toString(),
      title: (json['title'] ?? 'Sin título').toString(),
      description: json['description']?.toString(),
      priority: json['priority']?.toString(),
      itemDate: (json['date'] ?? json['item_date'])?.toString(),
      itemTime: (json['time'] ?? json['item_time'])?.toString(),
      status: json['status']?.toString(),
      sourceExcerpt: json['source_excerpt']?.toString(), // Agrega esta línea
      notificationOffsets: json['notification_offsets'] is List
          ? (json['notification_offsets'] as List)
                .map((e) => int.tryParse(e.toString()))
                .whereType<int>()
                .toList()
          : null,
    );
  }

  /// Copia la actividad reemplazando sólo los campos indicados.
  ActivityItem copyWith({
    String? type,
    String? title,
    String? description,
    String? priority,
    String? itemDate,
    String? itemTime,
    String? status,
    List<int>? notificationOffsets,
  }) {
    return ActivityItem(
      id: id,
      recordingId: recordingId,
      type: type ?? this.type,
      title: title ?? this.title,
      description: description ?? this.description,
      priority: priority ?? this.priority,
      itemDate: itemDate ?? this.itemDate,
      itemTime: itemTime ?? this.itemTime,
      status: status ?? this.status,
      sourceExcerpt: sourceExcerpt,
      notificationOffsets: notificationOffsets ?? this.notificationOffsets,
    );
  }
}
