import 'package:uuid/uuid.dart';

enum DocumentCategory {
  applicationForm,
  ltfProof,
  feeWaiverProof,
  emailBackup,
  termsKfs,
  other;

  String get displayName {
    switch (this) {
      case DocumentCategory.applicationForm:
        return 'Application Form';
      case DocumentCategory.ltfProof:
        return 'Lifetime Free (LTF) Proof';
      case DocumentCategory.feeWaiverProof:
        return 'Fee Waiver / Deal Proof';
      case DocumentCategory.emailBackup:
        return 'Email Backup';
      case DocumentCategory.termsKfs:
        return 'Key Fact Statement / Terms';
      case DocumentCategory.other:
        return 'Other Document';
    }
  }

  String get badgeEmoji {
    switch (this) {
      case DocumentCategory.applicationForm:
        return '📝';
      case DocumentCategory.ltfProof:
        return '💎';
      case DocumentCategory.feeWaiverProof:
        return '🏷️';
      case DocumentCategory.emailBackup:
        return '✉️';
      case DocumentCategory.termsKfs:
        return '📑';
      case DocumentCategory.other:
        return '📄';
    }
  }
}

class VaultDocument {
  final String id;
  final String parentType; // 'card', 'account', 'institution'
  final String parentId;
  final String title;
  final DocumentCategory category;
  final String mimeType;
  final int fileSizeBytes;
  final String encryptedFilePath;
  final String? notes;
  final DateTime createdAt;

  VaultDocument({
    String? id,
    required this.parentType,
    required this.parentId,
    required this.title,
    this.category = DocumentCategory.applicationForm,
    this.mimeType = 'application/pdf',
    required this.fileSizeBytes,
    required this.encryptedFilePath,
    this.notes,
    DateTime? createdAt,
  })  : id = id ?? const Uuid().v4(),
        createdAt = createdAt ?? DateTime.now();

  String get formattedFileSize {
    if (fileSizeBytes < 1024) return '$fileSizeBytes B';
    if (fileSizeBytes < 1024 * 1024) {
      return '${(fileSizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(fileSizeBytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  bool get isPdf => mimeType == 'application/pdf';
  bool get isImage => mimeType.startsWith('image/');

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'parent_type': parentType,
      'parent_id': parentId,
      'title': title,
      'category': category.name,
      'mime_type': mimeType,
      'file_size_bytes': fileSizeBytes,
      'encrypted_file_path': encryptedFilePath,
      'notes': notes,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory VaultDocument.fromMap(Map<String, dynamic> map) {
    return VaultDocument(
      id: map['id'] as String,
      parentType: map['parent_type'] as String,
      parentId: map['parent_id'] as String,
      title: map['title'] as String,
      category: DocumentCategory.values.firstWhere(
        (e) => e.name == map['category'],
        orElse: () => DocumentCategory.applicationForm,
      ),
      mimeType: map['mime_type'] as String? ?? 'application/pdf',
      fileSizeBytes: map['file_size_bytes'] as int? ?? 0,
      encryptedFilePath: map['encrypted_file_path'] as String,
      notes: map['notes'] as String?,
      createdAt: DateTime.tryParse(map['created_at'] as String? ?? '') ?? DateTime.now(),
    );
  }
}
