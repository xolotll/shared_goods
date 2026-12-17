import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../domain/models/product.dart';
import '../../../domain/models/product_comment.dart';
import '../../../domain/models/rating.dart';

/// Товары группы.
final productsProvider =
    StreamProvider.autoDispose.family<List<Product>, String>(
        (ref, groupId) => ref.watch(productRepositoryProvider).watchProducts(groupId));

/// Один товар.
final productProvider = StreamProvider.autoDispose.family<Product?, String>(
    (ref, productId) => ref.watch(storeProvider).watchProduct(productId));

/// Оценки одного товара.
final productRatingsProvider =
    StreamProvider.autoDispose.family<List<Rating>, String>(
        (ref, productId) => ref.watch(ratingRepositoryProvider).watchProductRatings(productId));

/// Комментарии товара.
final productCommentsProvider =
    StreamProvider.autoDispose.family<List<ProductComment>, String>(
        (ref, productId) => ref.watch(storeProvider).watchComments(productId));

/// Количество комментариев товара.
final commentCountProvider = StreamProvider.autoDispose.family<int, String>(
    (ref, productId) => ref.watch(storeProvider).watchCommentCount(productId));
