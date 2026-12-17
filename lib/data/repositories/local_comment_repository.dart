import '../../core/utils/ids.dart';
import '../../domain/failures.dart';
import '../../domain/models/product_comment.dart';
import '../../domain/repositories/comment_repository.dart';
import '../store.dart';

class LocalCommentRepository implements CommentRepository {
  LocalCommentRepository({required this.store, IdGenerator? idGen})
      : _idGen = idGen ?? const IdGenerator();

  final DataStore store;
  final IdGenerator _idGen;

  @override
  Stream<List<ProductComment>> watchComments(String productId) =>
      store.watchComments(productId);

  @override
  int commentCountOfProduct(String productId) =>
      store.commentCountOfProduct(productId);

  @override
  Future<ProductComment> addComment({
    required String productId,
    required String authorId,
    required String text,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) throw const ValidationFailure('Комментарий пустой');
    final now = DateTime.now();
    final comment = ProductComment(
      id: _idGen.newId(),
      productId: productId,
      authorId: authorId,
      text: trimmed,
      createdAt: now,
      updatedAt: now,
    );
    store.putComment(comment);
    return comment;
  }

  ProductComment _commentOrThrow(String commentId) {
    final comment = store.commentById(commentId);
    if (comment == null) throw const NotFoundFailure('Комментарий не найден');
    return comment;
  }

  @override
  Future<void> updateComment({
    required String commentId,
    required String actorId,
    required String text,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) throw const ValidationFailure('Комментарий пустой');
    final comment = _commentOrThrow(commentId);
    if (comment.authorId != actorId) {
      throw const AccessDeniedFailure(
          'Редактировать можно только свой комментарий');
    }
    store.putComment(
        comment.copyWith(text: trimmed, updatedAt: DateTime.now()));
  }

  @override
  Future<void> deleteComment({
    required String commentId,
    required String actorId,
  }) async {
    final comment = _commentOrThrow(commentId);
    if (comment.authorId != actorId) {
      throw const AccessDeniedFailure('Удалять можно только свой комментарий');
    }
    store.removeComment(commentId);
  }
}
