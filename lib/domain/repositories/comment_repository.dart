import '../models/product_comment.dart';

/// Абстракция над бэкендом комментариев.
abstract class CommentRepository {
  Stream<List<ProductComment>> watchComments(String productId);

  int commentCountOfProduct(String productId);

  /// Новый комментарий от [authorId].
  Future<ProductComment> addComment({
    required String productId,
    required String authorId,
    required String text,
  });

  /// Редактировать можно только свой комментарий ([actorId] == автор).
  Future<void> updateComment({
    required String commentId,
    required String actorId,
    required String text,
  });

  /// Удалить можно только свой комментарий.
  Future<void> deleteComment({
    required String commentId,
    required String actorId,
  });
}
