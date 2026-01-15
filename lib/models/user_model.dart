import 'package:cloud_firestore/cloud_firestore.dart';

/// User data model representing a SafeHer user (User or Guardian)
class UserModel {
  final String uid;
  final String email;
  final String? name;
  final String? phone;
  final int? age;
  /// Public URL to the user's profile picture stored in Firebase Storage
  final String? photoUrl;
  /// Either 'girl' or 'guardian'.
  final String? role;
  /// True after the user completes the Profile page.
  final bool profileCompleted;
  final bool emailVerified;
  final DateTime createdAt;
  final DateTime updatedAt;

  UserModel({
    required this.uid,
    required this.email,
    this.name,
    this.phone,
    this.age,
    this.photoUrl,
    this.role,
    required this.profileCompleted,
    required this.emailVerified,
    required this.createdAt,
    required this.updatedAt,
  });

  factory UserModel.fromFirebaseUser(dynamic firebaseUser) => UserModel(
        uid: firebaseUser.uid,
        email: firebaseUser.email ?? '',
        name: firebaseUser.displayName,
        role: null,
        profileCompleted: false,
        emailVerified: firebaseUser.emailVerified,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

  factory UserModel.fromJson(Map<String, dynamic> json) => UserModel(
        uid: json['uid'] as String,
        email: json['email'] as String,
        name: json['name'] as String?,
        phone: json['phone'] as String?,
        age: json['age'] as int?,
        photoUrl: json['photoUrl'] as String?,
        role: json['role'] as String?,
        profileCompleted: json['profileCompleted'] as bool? ?? false,
        emailVerified: json['emailVerified'] as bool? ?? false,
        createdAt: (json['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
        updatedAt: (json['updatedAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      );

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'email': email,
        'name': name,
        'phone': phone,
        'age': age,
        'photoUrl': photoUrl,
        'role': role,
        'profileCompleted': profileCompleted,
        'emailVerified': emailVerified,
        'createdAt': Timestamp.fromDate(createdAt),
        'updatedAt': Timestamp.fromDate(updatedAt),
      };

  UserModel copyWith({
    String? uid,
    String? email,
    String? name,
    String? phone,
    int? age,
    String? photoUrl,
    String? role,
    bool? profileCompleted,
    bool? emailVerified,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) =>
      UserModel(
        uid: uid ?? this.uid,
        email: email ?? this.email,
        name: name ?? this.name,
        phone: phone ?? this.phone,
        age: age ?? this.age,
        photoUrl: photoUrl ?? this.photoUrl,
        role: role ?? this.role,
        profileCompleted: profileCompleted ?? this.profileCompleted,
        emailVerified: emailVerified ?? this.emailVerified,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );
}
