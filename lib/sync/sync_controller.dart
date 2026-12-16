import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/transaction_repository.dart';
import '../gmail/gmail_client.dart';
import 'sync_service.dart';

/// State sync untuk UI, hidup selama user login.
class SyncController extends ChangeNotifier {
  SyncController({
    required this.repository,
    required this.userEmail,
    this.ownerName,
    SyncService? service,
    Future<void> Function()? switchAccount,
  })  : _service = service ?? SyncService(repository: repository),
        _switchAccount = switchAccount ?? GmailClient.switchAccount;

  factory SyncController.forUser(SupabaseClient db, User user) {
    final meta = user.userMetadata;
    return SyncController(
      repository: TransactionRepository(db, user.id),
      userEmail: user.email ?? '',
      ownerName: (meta?['full_name'] ?? meta?['name']) as String?,
    );
  }

  final TransactionRepository repository;
  final String userEmail;
  final String? ownerName;
  final SyncService _service;
  final Future<void> Function() _switchAccount;

  bool busy = false;
  SyncResult? result;
  DateTime? lastSyncedAt;
  List<String> aliases = const [];
  String? aliasError;
  bool _disposed = false;

  Future<void> load() async {
    await _loadLastSynced();
    await _editAliases(() async {});
  }

  Future<void> sync({bool interactive = false}) async {
    if (busy) return;
    busy = true;
    _notify();
    result = await _service.run(
        userEmail: userEmail, ownerName: ownerName, interactive: interactive);
    await _loadLastSynced();
    busy = false;
    _notify();
  }

  Future<void> changeGmailAccount() async {
    if (busy) return;
    try {
      await _switchAccount();
    } catch (e) {
      result = SyncResult(error: 'Ganti akun dibatalkan atau gagal: $e');
      _notify();
      return;
    }
    await sync(interactive: true);
  }

  Future<void> addAlias(String alias) async {
    final value = alias.trim();
    if (value.isEmpty) return;
    await _editAliases(() => repository.addAlias(value));
  }

  Future<void> removeAlias(String alias) =>
      _editAliases(() => repository.removeAlias(alias));

  Future<void> _editAliases(Future<void> Function() change) async {
    try {
      await change();
      aliases = await repository.aliases();
      aliasError = null;
    } catch (e) {
      aliasError = 'Alias tidak bisa dimuat/disimpan: $e';
    }
    _notify();
  }

  Future<void> _loadLastSynced() async {
    try {
      lastSyncedAt = await repository.lastSyncedAt();
    } catch (e) {
      debugPrint('Gagal membaca sync_state: $e');
    }
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
