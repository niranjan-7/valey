import 'package:uuid/uuid.dart';

class BankAccount {
  final String id;
  final String institutionId;
  final String accountLabel;
  final String accountType; // Savings, Checking, Salary, Deposit
  final String accountNumber;
  final String? routingCode; // IFSC / Routing ABA / Sort Code
  final String? secondaryIdentifier; // UPI VPA / ACH / IBAN
  final String? branchName;
  final DateTime createdAt;

  BankAccount({
    String? id,
    required this.institutionId,
    required this.accountLabel,
    this.accountType = 'Savings',
    required this.accountNumber,
    this.routingCode,
    this.secondaryIdentifier,
    this.branchName,
    DateTime? createdAt,
  })  : id = id ?? const Uuid().v4(),
        createdAt = createdAt ?? DateTime.now();

  String get maskedAccountNumber {
    if (accountNumber.length <= 4) return accountNumber;
    return '•••• ${accountNumber.substring(accountNumber.length - 4)}';
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'institution_id': institutionId,
      'account_label': accountLabel,
      'account_type': accountType,
      'account_number': accountNumber,
      'routing_code': routingCode,
      'secondary_identifier': secondaryIdentifier,
      'branch_name': branchName,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory BankAccount.fromMap(Map<String, dynamic> map) {
    return BankAccount(
      id: map['id'] as String,
      institutionId: map['institution_id'] as String,
      accountLabel: map['account_label'] as String,
      accountType: map['account_type'] as String? ?? 'Savings',
      accountNumber: map['account_number'] as String,
      routingCode: map['routing_code'] as String?,
      secondaryIdentifier: map['secondary_identifier'] as String?,
      branchName: map['branch_name'] as String?,
      createdAt: DateTime.tryParse(map['created_at'] as String? ?? '') ?? DateTime.now(),
    );
  }
}
