import '../../repository/entries_repository.dart';
import '../../repository/entry_preferences_repository.dart';
import '../../repository/product_events_repository.dart';
import 'load_last_payment_method_use_case.dart';
import 'save_last_payment_method_use_case.dart';
import 'purge_entry_use_case.dart';
import 'restore_entry_use_case.dart';
import 'save_entry_use_case.dart';
import 'trash_entry_use_case.dart';
import 'watch_month_use_case.dart';
import 'watch_rejected_entries_use_case.dart';

/// 항목 UseCase 묶음. 그달 항목 공급자, 항목 입력 화면, 내역 탭, 휴지통이 읽는다.
class EntryUseCases {
  EntryUseCases(
    EntriesRepository entries,
    EntryPreferencesRepository preferences, {
    required DateTime Function() now,
    ProductEventsRepository events = const NoProductEventsRepository(),
  }) : loadLastPaymentMethod = LoadLastPaymentMethodUseCase(preferences),
       saveLastPaymentMethod = SaveLastPaymentMethodUseCase(preferences),
       watchMonth = WatchMonthUseCase(entries),
       watchRejectedEntries = WatchRejectedEntriesUseCase(entries),
       saveEntry = SaveEntryUseCase(entries, events),
       trashEntry = TrashEntryUseCase(entries, now),
       restoreEntry = RestoreEntryUseCase(entries),
       purgeEntry = PurgeEntryUseCase(entries, now);

  final LoadLastPaymentMethodUseCase loadLastPaymentMethod;
  final SaveLastPaymentMethodUseCase saveLastPaymentMethod;
  final WatchMonthUseCase watchMonth;
  final WatchRejectedEntriesUseCase watchRejectedEntries;
  final SaveEntryUseCase saveEntry;
  final TrashEntryUseCase trashEntry;
  final RestoreEntryUseCase restoreEntry;
  final PurgeEntryUseCase purgeEntry;
}
