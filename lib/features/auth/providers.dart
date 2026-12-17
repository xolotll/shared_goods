import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_providers.dart';
import '../../domain/models/user_profile.dart';

export '../../domain/models/user_profile.dart';

/// Текущая сессия (null — не авторизован).
final sessionProvider = StreamProvider<UserProfile?>(
    (ref) => ref.watch(authRepositoryProvider).watchSession());
