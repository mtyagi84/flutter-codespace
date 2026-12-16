import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/providers/session_provider.dart';
import '../../data/datasources/cash_transfer_local_ds.dart';
import '../../data/datasources/cash_transfer_remote_ds.dart';
import '../../data/repositories/cash_transfer_repository_impl.dart';
import '../../domain/repositories/cash_transfer_repository.dart';

final _cashTransferRemoteDsProvider = Provider<CashTransferRemoteDs>((_) => CashTransferRemoteDs());

// Drift is not available on Flutter Web; web sessions are always online.
final _cashTransferLocalDsProvider = Provider<CashTransferLocalDs?>(
  (ref) => kIsWeb ? null : CashTransferLocalDs(ref.watch(appDatabaseProvider)),
);

final cashTransferRepositoryProvider = Provider<CashTransferRepository>((ref) {
  final session = ref.watch(sessionProvider);
  return CashTransferRepositoryImpl(
    ref.watch(_cashTransferRemoteDsProvider),
    ref.watch(_cashTransferLocalDsProvider),
    session?.offlineMode ?? false,
  );
});
