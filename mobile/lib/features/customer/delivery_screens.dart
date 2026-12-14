import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/app_state.dart';
import '../../data/models.dart';
import '../../data/remote.dart';

// =====================================================================
// 13 Delivery days
// =====================================================================
class ScheduleScreen extends ConsumerStatefulWidget {
  const ScheduleScreen({super.key});
  @override
  ConsumerState<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends ConsumerState<ScheduleScreen> {
  late Frequency _freq;
  late Set<int> _days;
  late int _jars;
  late int _slot;
  /// The partner's delivery slots, e.g. "7–9 AM, 5–7 PM".
  late final List<String> _slots = () {
    final p = ref.read(appProvider).partner?.slots ?? '';
    final list = p.split(',').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
    return list.isEmpty ? ['Any time'] : list;
  }();

  @override
  void initState() {
    super.initState();
    final s = ref.read(appProvider).schedule;
    _freq = s?.frequency ?? Frequency.alternate;
    _days = {...?s?.weekdays};
    if (_days.isEmpty) _days = {1, 3, 5};
    _jars = s?.jarsPerDelivery ?? 1;
    _slot = s == null ? 0 : _slots.indexOf(s.slot).clamp(0, _slots.length - 1);
  }

  /// Estimate whether the plan's jars last until validity ends.
  (String, String, bool) _estimate(Subscription? sub) {
    if (sub == null) return ('Pick a plan first', 'The estimate appears once a plan is active.', true);
    final left = sub.jarsLeft;
    final daysLeft = sub.endsOn.difference(DateTime.now()).inDays;
    final double perDay = switch (_freq) {
      Frequency.daily => 7.0,
      Frequency.alternate => 3.5,
      Frequency.weekdays => _days.length.toDouble(),
    };
    final perWeek = perDay * _jars;
    if (perWeek == 0) return ('No delivery days picked', 'Pick at least one day.', false);
    final lastDays = (left / perWeek * 7).round();
    if (lastDays < daysLeft - 3) {
      return ('Runs out in about $lastDays days', '$left bottles at this pace finish before your plan ends (${dateOnly(sub.endsOn)}). Recharge early or deliver less often.', false);
    }
    if (lastDays > daysLeft + 3) {
      final unused = left - (perWeek * daysLeft / 7).floor();
      return ('About $unused bottles may be unused', 'Your plan ends ${dateOnly(sub.endsOn)}. Deliver more often to use them.', false);
    }
    return ('Fits your plan', '$left bottles at this pace last until about ${dateOnly(sub.endsOn)}.', true);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appProvider);
    final c = context.c;
    final (title, body, ok) = _estimate(s.subscription);
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return AppPage(
      title: 'Delivery days',
      subtitle: s.subscription == null ? null : '${s.subscription!.jarsLeft} bottles left',
      bottom: FilledButton(
        onPressed: _freq == Frequency.weekdays && _days.isEmpty
            ? null
            : () async {
                final ok = await ref.read(appProvider.notifier).saveSchedule(Schedule(frequency: _freq, weekdays: _days, jarsPerDelivery: _jars, slot: _slots[_slot]));
                if (!ok || !context.mounted) return;
                toast(context, 'Delivery days saved');
                context.go('/c/home');
              },
        child: const Text('Save delivery days'),
      ),
      children: [
        const FieldLabel('How often'),
        Segmented<Frequency>(
          options: const [(Frequency.daily, 'Daily'), (Frequency.alternate, 'Alternate days'), (Frequency.weekdays, 'Pick days')],
          value: _freq,
          onChanged: (f) => setState(() => _freq = f),
        ),
        if (_freq == Frequency.weekdays) ...[
          const Gap(12),
          ChoiceChips(
            labels: names,
            selected: {for (final d in _days) d - 1},
            onTap: (i) => setState(() => _days.contains(i + 1) ? _days.remove(i + 1) : _days.add(i + 1)),
          ),
        ],
        const FieldLabel('Bottles per delivery'),
        Stepper2(value: _jars, min: 1, max: 3, onChanged: (v) => setState(() => _jars = v)),
        const FieldLabel('Time slot'),
        ChoiceChips(labels: _slots, selected: {_slot}, onTap: (i) => setState(() => _slot = i)),
        const Gap(18),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: AppCard(
            key: ValueKey(title),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              IconChip(ok ? Icons.check_rounded : Icons.warning_amber_rounded, tone: ok ? Tone.ok : Tone.gold),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: TextStyle(fontWeight: FontWeight.w600, color: c.text)),
                  Muted(body),
                ]),
              ),
            ]),
          ),
        ),
        const Hint('Changes apply from the next delivery after today\'s 8 PM cut-off.'),
      ],
    );
  }
}

// =====================================================================
// 14 Skip or pause
// =====================================================================
class SkipPauseScreen extends ConsumerStatefulWidget {
  const SkipPauseScreen({super.key});
  @override
  ConsumerState<SkipPauseScreen> createState() => _SkipPauseScreenState();
}

class _SkipPauseScreenState extends ConsumerState<SkipPauseScreen> {
  bool _pause = false;
  DateTimeRange? _range;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appProvider);
    final ctrl = ref.read(appProvider.notifier);
    final rules = ref.watch(rulesProvider);
    final c = context.c;
    final start = dateOf(DateTime.now()).add(const Duration(days: 1));
    final first = start.subtract(Duration(days: start.weekday - 1)); // Monday of this week
    final deliveryDays = ctrl.upcomingDeliveryDays(days: 21).toSet();
    final skippedCount = s.skipped.where((d) => d.isAfter(dateOf(DateTime.now()))).length;
    final pauseDays = _range == null ? 0 : _range!.duration.inDays + 1;
    final tooLong = pauseDays > rules.maxPauseDays;

    return AppPage(
      title: 'Skip or pause',
      subtitle: 'Bottles stay in your plan',
      bottom: _pause
          ? FilledButton(
              onPressed: _range == null || tooLong
                  ? null
                  : () {
                      ctrl.pause(pauseDays);
                      toast(context, 'Plan paused ${dateOnly(_range!.start)} – ${dateOnly(_range!.end)}');
                      context.pop();
                    },
              child: Text(_range == null ? 'Pick dates to pause' : 'Pause $pauseDays days'),
            )
          : FilledButton(onPressed: () => context.pop(), child: const Text('Done')),
      children: [
        Segmented<bool>(options: const [(false, 'Skip days'), (true, 'Pause plan')], value: _pause, onChanged: (v) => setState(() => _pause = v)),
        const Gap(14),
        if (!_pause) ...[
          Muted('Tap a delivery day to skip it. Tomorrow can be changed until ${rules.cutoffHour > 12 ? rules.cutoffHour - 12 : rules.cutoffHour} PM tonight.'),
          const Gap(12),
          Row(children: [
            for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
              Expanded(child: Text(d, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.muted))),
          ]),
          const Gap(6),
          for (var w = 0; w < 3; w++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(children: [
                for (var i = 0; i < 7; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(child: _DayCell(day: first.add(Duration(days: w * 7 + i)), isDelivery: deliveryDays.contains(first.add(Duration(days: w * 7 + i))))),
                ],
              ]),
            ),
          const Gap(6),
          Row(children: [
            _Legend(color: c.primary, label: 'Delivery'),
            const SizedBox(width: 16),
            _Legend(color: c.danger, label: 'Skipped'),
            const SizedBox(width: 16),
            _Legend(color: c.muted, label: 'Locked'),
          ]),
          const Gap(16),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$skippedCount ${skippedCount == 1 ? 'delivery' : 'deliveries'} skipped', style: TextStyle(fontWeight: FontWeight.w600, color: c.text)),
              Muted('Skipped bottles stay in your plan. Your plan still ends on ${dateOnly(s.subscription?.endsOn ?? DateTime.now())}.'),
            ]),
          ),
        ] else ...[
          AppCard(
            onTap: () async {
              final r = await showDateRangePicker(
                context: context,
                firstDate: start,
                lastDate: start.add(const Duration(days: 90)),
                helpText: 'Pause deliveries',
              );
              if (r != null) setState(() => _range = r);
            },
            child: RowTile(
              icon: Icons.date_range_rounded,
              title: _range == null ? 'Choose pause dates' : '${dayShort(_range!.start)} – ${dayShort(_range!.end)}',
              subtitle: _range == null ? 'From and resume dates' : '$pauseDays days',
              chevron: false,
            ),
          ),
          const FieldLabel('Reason (optional)'),
          ChoiceChips(labels: const ['Travelling', 'Have extra water', 'Other'], selected: const {0}, onTap: (_) {}),
          const Gap(14),
          AppCard(
            color: tooLong ? c.dangerSoft : c.primarySoft,
            child: Row(children: [
              IconChip(tooLong ? Icons.error_outline_rounded : Icons.event_available_rounded, tone: tooLong ? Tone.danger : Tone.ok),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    tooLong
                        ? 'Up to ${rules.maxPauseDays} days per plan'
                        : 'Plan will end ${dateOnly((s.subscription?.endsOn ?? DateTime.now()).add(Duration(days: pauseDays)))}',
                    style: TextStyle(fontWeight: FontWeight.w600, color: c.text),
                  ),
                  Muted(tooLong ? 'Pick a shorter range, or cancel the plan instead.' : 'Validity moves forward by the paused days.'),
                ]),
              ),
            ]),
          ),
        ],
      ],
    );
  }
}

class _DayCell extends ConsumerWidget {
  const _DayCell({required this.day, required this.isDelivery});
  final DateTime day;
  final bool isDelivery;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appProvider);
    final ctrl = ref.read(appProvider.notifier);
    final c = context.c;
    final skipped = s.skipped.contains(day);
    final editable = isDelivery && ctrl.canChange(day);
    final locked = isDelivery && !editable;
    return Opacity(
      opacity: isDelivery ? 1 : 0.35,
      child: Material(
        color: skipped ? c.dangerSoft : c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: skipped ? c.danger : c.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: editable ? () => ctrl.toggleSkip(day) : (locked ? () => toast(context, 'Too late to change this day') : null),
          child: SizedBox(
            height: 52,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text('${day.day}', style: TextStyle(fontWeight: isDelivery ? FontWeight.w700 : FontWeight.w500, color: skipped ? c.danger : c.text)),
              if (isDelivery)
                Container(
                  margin: const EdgeInsets.only(top: 3),
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: skipped ? c.danger : (locked ? c.muted : c.primary)),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});
  final Color color;
  final String label;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Muted(label),
      ]);
}

// =====================================================================
// 15 Delivery details — QR + handover code the partner scans
// =====================================================================
class DeliveryDetailsScreen extends ConsumerWidget {
  const DeliveryDetailsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appProvider);
    final ctrl = ref.read(appProvider.notifier);
    final c = context.c;
    final next = ctrl.nextDelivery();
    final handover = ref.watch(deliveryCodeProvider).valueOrNull;
    final code = handover?.$1;
    Widget step(String t, String sub, bool done, bool last) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Column(children: [
            CircleAvatar(
              radius: 12,
              backgroundColor: done ? c.primary : c.surface2,
              child: done ? Icon(Icons.check_rounded, size: 15, color: c.primaryInk) : null,
            ),
            if (!last) Container(width: 2, height: 34, color: c.line),
          ]),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t, style: TextStyle(fontWeight: FontWeight.w600, color: c.text)),
              Muted(sub),
            ]),
          ),
        ]);
    return AppPage(
      title: 'Upcoming delivery',
      children: [
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(next == null ? 'Nothing scheduled' : '${dayShort(next)}${s.schedule == null ? '' : ' · ${s.schedule!.slot}'}', style: sora(19, color: c.text)),
            Muted('${s.schedule?.jarsPerDelivery ?? 1} bottle · ${s.address?.line1 ?? ''}, ${s.address?.floorText.toLowerCase() ?? ''}'),
            const Gap(14),
            step('Scheduled', "Added to ${s.partner?.name ?? 'your partner'}'s list at 8 PM", true, false),
            step('Out for delivery', "You'll get a notification", false, false),
            step('Delivered', 'Confirmed when the partner scans your QR', false, true),
          ]),
        ),
        const Gap(12),
        AppCard(
          child: Column(children: [
            Text('Show this when your bottle arrives', style: TextStyle(fontWeight: FontWeight.w700, color: c.text)),
            const Gap(12),
            if (code == null)
              const Padding(padding: EdgeInsets.all(12), child: Muted('Your code appears here once a delivery is scheduled.', align: TextAlign.center))
            else ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
              child: QrImageView(data: handover!.$2, size: 150, version: QrVersions.auto),
            ),
            const Gap(10),
            const Muted('or tell them the code'),
            const Gap(8),
            Row(mainAxisSize: MainAxisSize.min, children: [
              for (final d in code.split(''))
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 5),
                  width: 50,
                  height: 58,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(14)),
                  child: Text(d, style: sora(26, color: c.text)),
                ),
            ]),
            ],
            const Gap(10),
            const Muted('This confirms the delivery and opens your 3-hour window to report a problem.', align: TextAlign.center),
          ]),
        ),
        const Gap(12),
        ListGroup(children: [
          RowTile(
            leading: Avatar(s.partner?.initials ?? 'RP'),
            title: s.partner?.name ?? 'Your delivery partner',
            subtitle: 'Your delivery partner',
            onTap: () => context.push('/c/partner/${s.partnerId ?? 'p1'}'),
          ),
        ]),
        const Gap(12),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: () => context.push('/c/skip'), child: const Text('Skip'))),
          const SizedBox(width: 10),
          Expanded(child: OutlinedButton(onPressed: () => context.push('/c/schedule'), child: const Text('Change time'))),
        ]),
      ],
    );
  }
}

// =====================================================================
// 16 Report a problem (3-hour window)
// =====================================================================
class ReportIssueScreen extends ConsumerStatefulWidget {
  const ReportIssueScreen({super.key});
  @override
  ConsumerState<ReportIssueScreen> createState() => _ReportIssueScreenState();
}

class _ReportIssueScreenState extends ConsumerState<ReportIssueScreen> {
  final Set<int> _reasons = {1};
  final _note = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }
  bool _photo = false;
  static const _labels = ['Not delivered', 'Leaking or damaged bottle', 'Seal broken', 'Water tastes or smells odd', 'Wrong quantity', 'Partner behaviour', 'Other'];

  bool get _needsPhoto => _reasons.contains(1) || _reasons.contains(2);

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return AppPage(
      title: 'Report a problem',
      bottom: FilledButton(
        onPressed: _sending || _reasons.isEmpty || (_needsPhoto && !_photo)
            ? null
            : () async {
                setState(() => _sending = true);
                final ticket = await ref.read(appProvider.notifier).reportIssue([for (final i in _reasons) _labels[i]], _note.text.trim());
                if (!context.mounted) return;
                setState(() => _sending = false);
                if (ticket == null) return;
                toast(context, 'Report sent. Ticket #$ticket');
                context.pop();
              },
        child: Text(_needsPhoto && !_photo ? 'Add a photo to send' : 'Send report'),
      ),
      children: [
        AppCard(
          child: RowTile(icon: Icons.water_drop_outlined, tone: Tone.sky, title: 'Latest delivery', subtitle: ref.watch(appProvider.select((s) => s.partner?.name)) ?? 'Your delivery partner', trailing: const Pill('Report within 3 hours', tone: Tone.gold)),
        ),
        const FieldLabel('What went wrong?'),
        ChoiceChips(labels: _labels, selected: _reasons, onTap: (i) => setState(() => _reasons.contains(i) ? _reasons.remove(i) : _reasons.add(i))),
        FieldLabel(_needsPhoto ? 'Photo (required for damage or seal)' : 'Photo (optional)'),
        AppCard(
          onTap: () => setState(() => _photo = !_photo),
          child: SizedBox(
            height: 90,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(_photo ? Icons.check_circle_rounded : Icons.photo_camera_outlined, color: _photo ? c.ok : c.muted, size: 26),
              const Gap(6),
              Muted(_photo ? 'Photo added · tap to remove' : 'Add a photo of the bottle or seal'),
            ]),
          ),
        ),
        const FieldLabel('Anything else? (optional)'),
        TextField(controller: _note, maxLines: 3, decoration: fieldDecoration(context, hint: 'What happened')),
        const Hint('Your delivery partner and JalLink support both see this. Most reports are resolved within 24 hours.'),
      ],
    );
  }
}
