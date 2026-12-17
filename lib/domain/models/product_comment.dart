import 'package:flutter/foundation.dart';

/// Комментарий в карточке товара.
@immutable
class ProductComment {
  const ProductComment({
    required this.id,
    required this.productId,
    required this.authorId,
    required this.text,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String productId;
  final String authorId;
  final String text;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isEdited => updatedAt.difference(createdAt).inMilliseconds > 1000;

  ProductComment copyWith({String? text, DateTime? updatedAt}) =>
      ProductComment(
        id: id,
        productId: productId,
        authorId: authorId,
        text: text ?? this.text,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'productId': productId,
        'authorId': authorId,
        'text': text,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory ProductComment.fromJson(Map<String, dynamic> json) => ProductComment(
        id: json['id'] as String,
        productId: json['productId'] as String,
        authorId: json['authorId'] as String,
        text: json['text'] as String,
        createdAt: DateTime.parse(json['createdAt'] as String),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
      );

  @override
  bool operator ==(Object other) =>
      other is ProductComment &&
      other.id == id &&
      other.productId == productId &&
      other.authorId == authorId &&
      other.text == text &&
      other.createdAt == createdAt &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode =>
      Object.hash(id, productId, authorId, text, createdAt, updatedAt);
}
