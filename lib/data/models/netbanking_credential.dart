import 'package:uuid/uuid.dart';

class NetbankingCredential {
  final String id;
  final String institutionId;
  final String portalName; // Personal, Corporate, Card Portal
  final String username;
  final String password;
  final String? transactionPin; // T-PIN / 2nd-factor password
  final String? securityNotes;
  final DateTime createdAt;

  NetbankingCredential({
    String? id,
    required this.institutionId,
    this.portalName = 'Personal Banking',
    required this.username,
    required this.password,
    this.transactionPin,
    this.securityNotes,
    DateTime? createdAt,
  })  : id = id ?? const Uuid().v4(),
        createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'institution_id': institutionId,
      'portal_name': portalName,
      'username': username,
      'password': password,
      'transaction_pin': transactionPin,
      'security_notes': securityNotes,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory NetbankingCredential.fromMap(Map<String, dynamic> map) {
    return NetbankingCredential(
      id: map['id'] as String,
      institutionId: map['institution_id'] as String,
      portalName: map['portal_name'] as String? ?? 'Personal Banking',
      username: map['username'] as String,
      password: map['password'] as String,
      transactionPin: map['transaction_pin'] as String?,
      securityNotes: map['security_notes'] as String?,
      createdAt: DateTime.tryParse(map['created_at'] as String? ?? '') ?? DateTime.now(),
    );
  }
}
