import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../common/constants/currencies.dart';
import '../../../../common/theme/app_sizes.dart';
import '../../../../common/theme/app_typography.dart';
import '../../../../common/theme/odyssey_tokens.dart';
import '../../../../common/utils/trip_format.dart';
import '../../../../common/widgets/odyssey/odyssey.dart';
import '../../../activities/presentation/providers/activities_provider.dart';
import '../../../documents/presentation/providers/documents_provider.dart';
import '../../../expenses/presentation/providers/expenses_provider.dart';
import '../../../memories/presentation/providers/memories_provider.dart';
import '../../../packing/presentation/providers/packing_provider.dart';
import '../../data/models/trip_model.dart';

/// The overview panel of trip detail.
///
/// Not a screen in the handoff, so it is built from the system: the From / To
/// pair, the notes, and a grouped card summarising what the other panels hold.
class TripOverviewTab extends ConsumerWidget {
  const TripOverviewTab({
    super.key,
    required this.trip,
    required this.duration,
    required this.onOpenTab,
  });

  final TripModel trip;
  final int duration;

  /// Switches trip detail to the named panel.
  final ValueChanged<String> onOpenTab;

  static String _symbolFor(String code) {
    for (final currency in commonCurrencies) {
      if (currency.code == code) return currency.symbol;
    }
    return code;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.odyssey;

    final start = TripFormat.parse(trip.startDate);
    final end = TripFormat.parse(trip.endDate);
    final countdown = TripFormat.countdown(start, end);

    final activities = ref.watch(tripActivitiesProvider(trip.id));
    final packing = ref.watch(tripPackingProvider(trip.id));
    final expenses = ref.watch(tripExpensesProvider(trip.id));
    final documents = ref.watch(tripDocumentsProvider(trip.id));
    final memories = ref.watch(tripMemoriesProvider(trip.id));

    final symbol = _symbolFor(trip.displayCurrency);

    // Only once every panel has answered: a trip that is still loading looks
    // exactly like an empty one.
    final isEmpty =
        !activities.isLoading &&
        !packing.isLoading &&
        !expenses.isLoading &&
        !documents.isLoading &&
        !memories.isLoading &&
        activities.total == 0 &&
        packing.total == 0 &&
        expenses.expenses.isEmpty &&
        documents.documents.isEmpty &&
        memories.memories.isEmpty;
    final now = DateTime.now();
    final isOver =
        end != null && end.isBefore(DateTime(now.year, now.month, now.day));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isEmpty) ...[
          _StartHere(
            isOver: isOver,
            onOpenTab: onOpenTab,
          ),
          const SizedBox(height: AppSizes.space18),
        ],
        Row(
          children: [
            Expanded(
              child: ValueCard(
                label: 'From',
                value: start == null ? null : TripFormat.longDate(start),
              ),
            ),
            const SizedBox(width: AppSizes.space10),
            Expanded(
              child: ValueCard(
                label: 'To',
                value: end == null ? null : TripFormat.longDate(end),
              ),
            ),
          ],
        ),

        if (countdown != null) ...[
          const SizedBox(height: AppSizes.space12),
          OdysseyCard(
            radius: AppSizes.radiusRow,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                const Expanded(child: EyebrowLabel('Status')),
                Text(
                  countdown,
                  style: AppTypography.caption.copyWith(color: t.ink),
                ),
              ],
            ),
          ),
        ],

        if (trip.description != null && trip.description!.isNotEmpty) ...[
          const SizedBox(height: AppSizes.space12),
          OdysseyCard(
            radius: AppSizes.radiusTile,
            padding: const EdgeInsets.all(AppSizes.space18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const EyebrowLabel('Notes'),
                const SizedBox(height: AppSizes.space10),
                Text(
                  trip.description!,
                  style: AppTypography.body.copyWith(color: t.ink2),
                ),
              ],
            ),
          ),
        ],

        if (trip.tags != null && trip.tags!.isNotEmpty) ...[
          const SizedBox(height: AppSizes.space12),
          Wrap(
            spacing: AppSizes.space8,
            runSpacing: AppSizes.space8,
            children: [
              for (final tag in trip.tags!)
                OdysseyChip(label: tag, selected: false),
            ],
          ),
        ],

        const SizedBox(height: AppSizes.space18),
        const EyebrowLabel('In this trip'),
        const SizedBox(height: AppSizes.space12),

        // A count per panel, so the overview says what is actually in the trip
        // rather than repeating the stat row above it.
        GroupedCard(
          children: [
            // Each row waits on its own panel. 'No list' and 'Nothing yet'
            // are answers, and a panel that has not loaded has not given one.
            _SummaryRow(
              label: 'Plans',
              onTap: () => onOpenTab('Plan'),
              value: '${activities.total}',
              loading: activities.isLoading,
            ),
            _SummaryRow(
              label: 'Packing',
              onTap: () => onOpenTab('Packing'),
              value: packing.total == 0
                  ? 'No list'
                  : '${packing.packedCount} of ${packing.total} packed',
              loading: packing.isLoading,
            ),
            _SummaryRow(
              label: 'Spend',
              onTap: () => onOpenTab('Spend'),
              value: expenses.expenses.isEmpty
                  ? 'Nothing yet'
                  : TripFormat.compactMoney(expenses.totalAmount, symbol),
              loading: expenses.isLoading,
            ),
            _SummaryRow(
              label: 'Documents',
              onTap: () => onOpenTab('Documents'),
              value: '${documents.documents.length}',
              loading: documents.isLoading,
            ),
            _SummaryRow(
              label: 'Memories',
              onTap: () => onOpenTab('Memories'),
              value: '${memories.memories.length}',
              loading: memories.isLoading,
            ),
          ],
        ),
      ],
    );
  }
}

/// What to do first in a trip with nothing in it.
///
/// A new trip opened on five rows of zeros and a five-step tour. This offers
/// the one next thing instead, and goes away once anything has been added.
class _StartHere extends StatelessWidget {
  const _StartHere({
    required this.isOver,
    required this.onOpenTab,
  });

  /// A trip already taken is journalled, not planned.
  final bool isOver;

  final ValueChanged<String> onOpenTab;

  @override
  Widget build(BuildContext context) {
    final t = context.odyssey;
    final (prompt, first, second) = switch (isOver) {
      false => (
          'Add the first thing you want to do there.',
          ('Plan something', 'Plan'),
          ('Start a packing list', 'Packing'),
        ),
      true => (
          'Add a photo from the trip and it becomes your journal.',
          ('Add a memory', 'Memories'),
          ('Log what you spent', 'Spend'),
        ),
    };
    return OdysseyCard(
      radius: AppSizes.radiusTile,
      padding: const EdgeInsets.all(AppSizes.space18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const EyebrowLabel('Start here'),
          const SizedBox(height: AppSizes.space10),
          Text(
            prompt,
            style: AppTypography.body.copyWith(color: t.ink2),
          ),
          const SizedBox(height: AppSizes.space14),
          PillButton(
            label: first.$1,
            style: PillStyle.brand,
            onPressed: () => onOpenTab(first.$2),
          ),
          const SizedBox(height: AppSizes.space8),
          PillButton(
            label: second.$1,
            style: PillStyle.outline,
            onPressed: () => onOpenTab(second.$2),
          ),
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
    required this.onTap,
    this.loading = false,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  /// Draws the value as a skeleton. See the note at the call site.
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final t = context.odyssey;
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: AppTypography.rowLabel.copyWith(color: t.ink),
              ),
            ),
            if (loading)
              const Skeleton(width: AppSizes.summaryValueSkeleton, height: 11)
            else
              Text(value, style: AppTypography.caption.copyWith(color: t.ink3)),
          ],
        ),
      ),
    );
  }
}
