import 'package:flutter/foundation.dart';

/// Настройки группы.
@immutable
class GroupSettings {
  const GroupSettings({
    this.hideOthersRatingsUntilRated = false,
    this.divergenceThreshold = 3,
  });

  /// «Скрывать чужие оценки до выставления своей».
  final bool hideOthersRatingsUntilRated;

  /// Порог расхождения оценок (в баллах по 10-балльной шкале):
  /// если разница между средними оценками участников >= порога,
  /// товар помечается как «спорный».
  final double divergenceThreshold;

  GroupSettings copyWith({
    bool? hideOthersRatingsUntilRated,
    double? divergenceThreshold,
  }) =>
      GroupSettings(
        hideOthersRatingsUntilRated:
            hideOthersRatingsUntilRated ?? this.hideOthersRatingsUntilRated,
        divergenceThreshold: divergenceThreshold ?? this.divergenceThreshold,
      );

  Map<String, dynamic> toJson() => {
        'hideOthersRatingsUntilRated': hideOthersRatingsUntilRated,
        'divergenceThreshold': divergenceThreshold,
      };

  factory GroupSettings.fromJson(Map<String, dynamic> json) => GroupSettings(
        hideOthersRatingsUntilRated:
            (json['hideOthersRatingsUntilRated'] as bool?) ?? false,
        divergenceThreshold:
            (json['divergenceThreshold'] as num?)?.toDouble() ?? 3,
      );

  @override
  bool operator ==(Object other) =>
      other is GroupSettings &&
      other.hideOthersRatingsUntilRated == hideOthersRatingsUntilRated &&
      other.divergenceThreshold == divergenceThreshold;

  @override
  int get hashCode =>
      Object.hash(hideOthersRatingsUntilRated, divergenceThreshold);
}

/// Общая группа пользователей.
@immutable
class Group {
  const Group({
    required this.id,
    required this.name,
    required this.ownerId,
    required this.memberIds,
    required this.inviteCode,
    required this.settings,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String ownerId;

  /// Порядок стабильный: владелец первым, остальные по времени входа.
  final List<String> memberIds;
  final String inviteCode;
  final GroupSettings settings;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool isOwner(String userId) => ownerId == userId;
  bool isMember(String userId) => memberIds.contains(userId);

  Group copyWith({
    String? name,
    String? ownerId,
    List<String>? memberIds,
    String? inviteCode,
    GroupSettings? settings,
    DateTime? updatedAt,
  }) =>
      Group(
        id: id,
        name: name ?? this.name,
        ownerId: ownerId ?? this.ownerId,
        memberIds: memberIds ?? this.memberIds,
        inviteCode: inviteCode ?? this.inviteCode,
        settings: settings ?? this.settings,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'ownerId': ownerId,
        'memberIds': memberIds,
        'inviteCode': inviteCode,
        'settings': settings.toJson(),
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory Group.fromJson(Map<String, dynamic> json) => Group(
        id: json['id'] as String,
        name: json['name'] as String,
        ownerId: json['ownerId'] as String,
        memberIds:
            (json['memberIds'] as List).cast<String>().toList(growable: false),
        inviteCode: json['inviteCode'] as String,
        settings:
            GroupSettings.fromJson(json['settings'] as Map<String, dynamic>),
        createdAt: DateTime.parse(json['createdAt'] as String),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
      );

  @override
  bool operator ==(Object other) =>
      other is Group &&
      other.id == id &&
      other.name == name &&
      other.ownerId == ownerId &&
      listEquals(other.memberIds, memberIds) &&
      other.inviteCode == inviteCode &&
      other.settings == settings &&
      other.createdAt == createdAt &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hashAll([
        id,
        name,
        ownerId,
        Object.hashAll(memberIds),
        inviteCode,
        settings,
        createdAt,
        updatedAt,
      ]);
}
