part of '../profile.dart';

class AttendanceInfo {
  AttendanceInfo({
    required this.courseName,
    required this.courseCode,
    required this.attend,
    required this.missed,
    required this.totalClasses,
  });

  final String courseName;
  final String courseCode;
  final int attend;
  final int missed;
  final int totalClasses;

  factory AttendanceInfo.fromJson(Map<String, dynamic> json) {
    return AttendanceInfo(
      courseName: json['courseName'] as String? ?? '',
      courseCode: json['courseCode'] as String? ?? '',
      attend: (json['attend'] as num?)?.toInt() ?? 0,
      missed: (json['missed'] as num?)?.toInt() ?? 0,
      totalClasses: (json['totalClasses'] as num?)?.toInt() ?? 0,
    );
  }
}

class PaymentInfo {
  PaymentInfo({
    required this.paymentStatus,
    required this.payslipNumber,
    required this.paymentType,
    required this.requestDate,
    required this.dueDate,
    required this.totalAmount,
    required this.semesterSessionId,
    this.installmentEnabled = false,
    this.installmentNumber = 0,
  });

  final String paymentStatus;
  final String payslipNumber;
  final String paymentType;
  final DateTime requestDate;
  final DateTime dueDate;
  final double totalAmount;
  final int semesterSessionId;
  final bool installmentEnabled;
  final int installmentNumber;

  factory PaymentInfo.fromJson(Map<String, dynamic> json) {
    return PaymentInfo(
      paymentStatus: json['paymentStatus'] as String? ?? '',
      payslipNumber: json['payslipNumber'] as String? ?? '',
      paymentType: json['paymentType'] as String? ?? '',
      requestDate:
          DateTime.tryParse(json['requestDate']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      dueDate:
          DateTime.tryParse(json['dueDate']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      totalAmount: (json['totalAmount'] as num?)?.toDouble() ?? 0,
      semesterSessionId: (json['semesterSessionId'] as num?)?.toInt() ?? 0,
      installmentEnabled: json['installmentEnabled'] == true,
      installmentNumber: (json['installmentNumber'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'paymentStatus': paymentStatus,
    'payslipNumber': payslipNumber,
    'paymentType': paymentType,
    'requestDate': requestDate.toIso8601String(),
    'dueDate': dueDate.toIso8601String(),
    'totalAmount': totalAmount,
    'semesterSessionId': semesterSessionId,
    'installmentEnabled': installmentEnabled,
    'installmentNumber': installmentNumber,
  };
}
