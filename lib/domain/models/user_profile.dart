// Расширение String.characters для корректной работы с эмодзи/юникодом.
import 'package:characters/characters.dart';
import 'package:flutter/foundation.dart';

/// Профиль пользователя (без учетных данных — только публичные данные).
@immutable
class UserProfile {
  const UserProfile({
    required this.id,
    required this.email,
    required this.name,
    this.photoUrl,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String email;
  final String name;

  /// Локальный путь к выбранной аватарке (опционально).
  final String? photoUrl;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Инициалы для аватара: «Анна Петрова» -> «АП».
  String get initials {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.characters.first.toUpperCase();
    return (parts.first.characters.first + parts.last.characters.first)
        .toUpperCase();
  }

  UserProfile copyWith({
    String? name,
    String? email,
    Object? photoUrl = _unset,
    DateTime? updatedAt,
  }) =>
      UserProfile(
        id: id,
        email: email ?? this.email,
        name: name ?? this.name,
        photoUrl: photoUrl == _unset
            ? this.photoUrl
            : photoUrl as String?,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'email': email,
        'name': name,
        'photoUrl': photoUrl,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
        id: json['id'] as String,
        email: json['email'] as String,
        name: json['name'] as String,
        photoUrl: json['photoUrl'] as String?,
        createdAt: DateTime.parse(json['createdAt'] as String),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
      );

  static const _unset = Object();

  @override
  bool operator ==(Object other) =>
      other is UserProfile &&
      other.id == id &&
      other.email == email &&
      other.name == name &&
      other.photoUrl == photoUrl &&
      other.createdAt == createdAt &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode =>
      Object.hash(id, email, name, photoUrl, createdAt, updatedAt);
}
