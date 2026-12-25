import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:mspay/core/services/supabase_service.dart';

class CachedPackage {
  final String id;
  final String providerCode; // 'clubkonnect' | 'vtpass'
  final String serviceType;
  final String serviceId;
  final String packageCode;
  final String packageName;
  final double baseAmount;
  final String dataType;
  final bool isAvailable;
  final DateTime? updatedAt;

  const CachedPackage({
    required this.id,
    required this.providerCode,
    required this.serviceType,
    required this.serviceId,
    required this.packageCode,
    required this.packageName,
    required this.baseAmount,
    this.dataType = '',
    this.isAvailable = true,
    this.updatedAt,
  });

  factory CachedPackage.fromJson(Map<String, dynamic> json) => CachedPackage(
        id: json['id'].toString(),
        providerCode: (json['provider_code'] ?? '').toString().toLowerCase(),
        serviceType: (json['service_type'] ?? '').toString(),
        serviceId: (json['service_id'] ?? '').toString().toLowerCase(),
        packageCode: (json['package_code'] ?? '').toString(),
        packageName: (json['package_name'] ?? '').toString(),
        baseAmount: (json['base_amount'] as num?)?.toDouble() ??
            double.tryParse((json['base_amount'] ?? '0').toString()) ??
            0.0,
        dataType: (json['data_type'] ?? '').toString(),
        isAvailable: json['is_available'] as bool? ?? true,
        updatedAt: json['updated_at'] != null
            ? DateTime.tryParse(json['updated_at'].toString())
            : null,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'provider_code': providerCode,
        'service_type': serviceType,
        'service_id': serviceId,
        'package_code': packageCode,
        'package_name': packageName,
        'base_amount': baseAmount,
        'data_type': dataType,
        'is_available': isAvailable,
        if (updatedAt != null) 'updated_at': updatedAt!.toIso8601String(),
      };
}

class CatalogSyncSummary {
  final int totalFetched;
  final int added;
  final int updated;
  final int removed;
  final Map<String, dynamic> providers;
  final DateTime syncedAt;

  const CatalogSyncSummary({
    required this.totalFetched,
    required this.added,
    required this.updated,
    required this.removed,
    required this.providers,
    required this.syncedAt,
  });
}

/// Stale-while-revalidate package catalog cache covering ALL vending providers
/// (ClubKonnect + VTPass).
///
/// 1. Hydrates instantly from SharedPreferences for zero-spinner loads.
/// 2. Pulls latest snapshot from public.provider_packages_cache in Supabase.
/// 3. Watches live changes from the server via Supabase Realtime + background sync.
class PackageCatalogService {
  static const String _prefsKey = 'cached_provider_packages_v1';
  static const String _prefsSyncedAtKey = 'cached_provider_packages_synced_at_v1';

  static final ValueNotifier<int> version = ValueNotifier<int>(0);
  static final ValueNotifier<String?> lastServerNotice = ValueNotifier<String?>(null);

  static List<CachedPackage> _packages = [];
  static DateTime? _lastSyncedAt;
  static RealtimeChannel? _realtimeChannel;
  static Timer? _bgTimer;
  static bool _isInitialized = false;
  static bool _isSyncing = false;
  static bool _isLoadingFromDb = false;

  static List<CachedPackage> get packages => List.unmodifiable(_packages);
  static DateTime? get lastSyncedAt => _lastSyncedAt;
  static bool get isSyncing => _isSyncing;
  static bool get isLoadingFromDb => _isLoadingFromDb;

  static int countByProvider(String providerCode) => _packages
      .where((p) => p.isAvailable && p.providerCode == providerCode.toLowerCase())
      .length;

  static Future<void> init() async {
    if (_isInitialized) return;
    _isInitialized = true;
    await _hydrateLocalCache();
    unawaited(refreshFromServer());
    _subscribeRealtime();
    _startBackgroundWatcher();
  }

  static Future<void> _hydrateLocalCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      final syncedRaw = prefs.getString(_prefsSyncedAtKey);
      if (syncedRaw != null) {
        _lastSyncedAt = DateTime.tryParse(syncedRaw);
      }
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List<dynamic>;
        _packages = decoded
            .map((e) => CachedPackage.fromJson(Map<String, dynamic>.from(e as Map)))
            .where((p) => p.isAvailable)
            .toList();
        version.value++;
      }
    } catch (e) {
      debugPrint('PackageCatalogService local hydrate error: $e');
    }
  }

  static Future<void> _persistLocalCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode(_packages.map((p) => p.toJson()).toList()),
      );
      if (_lastSyncedAt != null) {
        await prefs.setString(_prefsSyncedAtKey, _lastSyncedAt!.toIso8601String());
      }
    } catch (e) {
      debugPrint('PackageCatalogService local persist error: $e');
    }
  }

  /// Fast single-query read from Supabase public.provider_packages_cache.
  static Future<void> refreshFromServer() async {
    if (_isLoadingFromDb) return;
    _isLoadingFromDb = true;
    try {
      final res = await SupabaseService.client
          .from('provider_packages_cache')
          .select('id, provider_code, service_type, service_id, package_code, package_name, base_amount, data_type, is_available, updated_at')
          .eq('is_available', true)
          .order('service_type')
          .order('service_id')
          .order('base_amount')
          .limit(5000);

      final fresh = List<Map<String, dynamic>>.from(res as List)
          .map(CachedPackage.fromJson)
          .toList();
      final changed = _hasQuickDiff(_packages, fresh);
      _packages = fresh;
      _lastSyncedAt = DateTime.now();
      if (changed) {
        await _persistLocalCache();
        version.value++;
      }
    } catch (e) {
      debugPrint('PackageCatalogService refreshFromServer error: $e');
    } finally {
      _isLoadingFromDb = false;
    }
  }

  /// Admin/Staff trigger: fetches latest packages from BOTH ClubKonnect & VTPass
  /// on the server, persists only changed rows, and broadcasts updates via Realtime.
  static Future<CatalogSyncSummary?> syncBothProvidersOnServer({
    String provider = 'all',
  }) async {
    if (_isSyncing) return null;
    _isSyncing = true;
    version.value++;
    try {
      final res = await SupabaseService.client.functions.invoke(
        'vtpass',
        body: {
          'endpoint': 'sync-catalog',
          'body': {'provider': provider},
        },
      );

      if (res.status == 200 && res.data is Map) {
        final data = Map<String, dynamic>.from(res.data as Map);
        if (data['code'] == '000') {
          final summary = CatalogSyncSummary(
            totalFetched: (data['total_fetched'] as num?)?.toInt() ?? 0,
            added: (data['added'] as num?)?.toInt() ?? 0,
            updated: (data['updated'] as num?)?.toInt() ?? 0,
            removed: (data['removed'] as num?)?.toInt() ?? 0,
            providers: data['providers'] is Map
                ? Map<String, dynamic>.from(data['providers'] as Map)
                : const {},
            syncedAt: DateTime.tryParse((data['synced_at'] ?? '').toString()) ??
                DateTime.now(),
          );
          await refreshFromServer();
          final diffTotal = summary.added + summary.updated + summary.removed;
          lastServerNotice.value = diffTotal > 0
              ? 'Synced ${summary.totalFetched} packages (+${summary.added} new, ${summary.updated} updated, ${summary.removed} removed)'
              : 'All ${summary.totalFetched} packages are up to date';
          return summary;
        }
      }
      debugPrint('PackageCatalogService sync failed: ${res.status} ${res.data}');
      return null;
    } catch (e) {
      debugPrint('PackageCatalogService sync error: $e');
      return null;
    } finally {
      _isSyncing = false;
      version.value++;
    }
  }

  static void _subscribeRealtime() {
    try {
      _realtimeChannel?.unsubscribe();
      // Delta-only Postgres Changes listener avoids re-sending all 500+ rows over WebSocket.
      _realtimeChannel = SupabaseService.client
          .channel('provider_packages_cache_deltas')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'provider_packages_cache',
            callback: (payload) {
              _applyRealtimeDelta(payload);
            },
          )
          .subscribe();
    } catch (e) {
      debugPrint('PackageCatalogService realtime subscribe error: $e');
    }
  }

  static void _applyRealtimeDelta(PostgresChangePayload payload) {
    try {
      final list = List<CachedPackage>.from(_packages);
      bool changed = false;

      if (payload.eventType == PostgresChangeEvent.delete) {
        final oldId = payload.oldRecord['id']?.toString();
        if (oldId != null) {
          final before = list.length;
          list.removeWhere((p) => p.id == oldId);
          changed = list.length != before;
        }
      } else {
        final rec = payload.newRecord;
        if (rec.isEmpty || rec['id'] == null) return;
        final updated = CachedPackage.fromJson(Map<String, dynamic>.from(rec));
        final idx = list.indexWhere((p) => p.id == updated.id);
        if (!updated.isAvailable) {
          if (idx != -1) {
            list.removeAt(idx);
            changed = true;
          }
        } else if (idx != -1) {
          list[idx] = updated;
          changed = true;
        } else {
          list.add(updated);
          changed = true;
        }
      }

      if (changed) {
        _packages = list;
        _lastSyncedAt = DateTime.now();
        unawaited(_persistLocalCache());
        lastServerNotice.value = 'Package catalog updated live from server';
        version.value++;
      }
    } catch (e) {
      debugPrint('PackageCatalogService delta apply error: $e');
    }
  }

  static bool _hasQuickDiff(List<CachedPackage> a, List<CachedPackage> b) {
    if (a.length != b.length) return true;
    final mapA = {for (final x in a) x.id: '${x.packageName}|${x.baseAmount}|${x.dataType}'};
    for (final y in b) {
      if (mapA[y.id] != '${y.packageName}|${y.baseAmount}|${y.dataType}') {
        return true;
      }
    }
    return false;
  }

  static void _startBackgroundWatcher() {
    _bgTimer?.cancel();
    // Periodically re-check DB snapshot in case a realtime socket silently dropped.
    _bgTimer = Timer.periodic(const Duration(minutes: 10), (_) {
      unawaited(refreshFromServer());
    });
  }

  static void dispose() {
    _realtimeChannel?.unsubscribe();
    _realtimeChannel = null;
    _bgTimer?.cancel();
  }
}
