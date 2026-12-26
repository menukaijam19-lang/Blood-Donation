import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'update.dart';

const brandRed = Color(0xFFB3261E);
const okGreen = Color(0xFF1F7A4D);
const warnAmber = Color(0xFF9A5B00);

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// '2026-12-16' -> '16 Dec 2026'
String fmtDate(dynamic iso) {
  if (iso == null || iso.toString().isEmpty) return '—';
  final d = DateTime.tryParse(iso.toString());
  if (d == null) return iso.toString();
  final l = d.toLocal();
  return '${l.day} ${_months[l.month - 1]} ${l.year}';
}

String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String timeAgo(dynamic iso) {
  final d = DateTime.tryParse(iso?.toString() ?? '');
  if (d == null) return '';
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  if (diff.inDays < 30) return '${diff.inDays} d ago';
  return fmtDate(iso);
}

void showMsg(BuildContext context, Object msg, {bool error = false}) {
  final m = ScaffoldMessenger.maybeOf(context);
  m?.hideCurrentSnackBar();
  m?.showSnackBar(
    SnackBar(
      content: Text(msg.toString()),
      backgroundColor: error ? brandRed : null,
      behavior: SnackBarBehavior.floating,
    ),
  );
}

Future<void> callPhone(BuildContext context, String phone) async {
  final ok = await launchUrl(
    Uri(scheme: 'tel', path: phone.replaceAll(RegExp(r'[^\d+]'), '')),
  );
  if (!ok && context.mounted) {
    showMsg(context, 'Could not open the phone app', error: true);
  }
}

Future<void> smsPhone(BuildContext context, String phone, String body) async {
  final ok = await launchUrl(
    Uri(
      scheme: 'sms',
      path: phone.replaceAll(RegExp(r'[^\d+]'), ''),
      queryParameters: {'body': body},
    ),
  );
  if (!ok && context.mounted) {
    showMsg(context, 'Could not open messages', error: true);
  }
}

Future<void> openSite(BuildContext context) async {
  final ok = await launchUrl(
    Uri.parse(siteUrl),
    mode: LaunchMode.externalApplication,
  );
  if (!ok && context.mounted) {
    showMsg(context, 'Open $siteUrl in your browser', error: true);
  }
}

Future<void> shareText(String text, {String? subject}) =>
    SharePlus.instance.share(ShareParams(text: text, subject: subject));

/// Message for WhatsApp / Viber / Facebook so friends and family can spread a request.
String requestShareText(Json r) {
  final units = (r['units'] as num).toInt();
  final urgent = r['urgency'] == 'Normal' || r['urgency'] == null
      ? ''
      : '${r['urgency'].toString().toUpperCase()}: ';
  return [
    '🩸 $urgent${r['blood_group']} blood needed',
    '$units unit${units == 1 ? '' : 's'} of ${r['component']} for ${r['patient_name']}',
    'Hospital: ${r['hospital']}, ${r['district']}',
    if (r['needed_by'] != null) 'Needed by: ${fmtDate(r['needed_by'])}',
    if (r['contact_phone'] != null)
      'Contact: ${r['contact_name']}, ${r['contact_phone']}',
    '',
    'Safe donor groups: ${Session.I.compatibleFor(r['blood_group']).join(', ')}',
    'Please share. Find donors with the free Blood Bank app: $siteUrl',
  ].join('\n');
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
  bool danger = false,
  String cancel = 'Keep it',
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: Text(cancel),
        ),
        FilledButton(
          style: danger
              ? FilledButton.styleFrom(backgroundColor: brandRed)
              : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return r ?? false;
}

class GroupBadge extends StatelessWidget {
  const GroupBadge(this.group, {super.key, this.size = 14});
  final String group;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    constraints: BoxConstraints(minWidth: size * 3),
    padding: EdgeInsets.symmetric(horizontal: size * .45, vertical: size * .2),
    decoration: BoxDecoration(
      color: brandRed,
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(
      group,
      textAlign: TextAlign.center,
      style: TextStyle(
        color: Colors.white,
        fontWeight: FontWeight.w700,
        fontSize: size,
      ),
    ),
  );
}

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, required this.color, this.filled = false});
  final String text;
  final Color color;
  final bool filled;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: filled ? color : color.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: filled ? Colors.white : color,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class EligibilityPill extends StatelessWidget {
  const EligibilityPill(this.d, {super.key});
  final Json d;
  @override
  Widget build(BuildContext context) {
    if (d['eligible'] == true) {
      return const Pill('Can donate now', color: okGreen);
    }
    final next = d['next_eligible'];
    final reasons = (d['reasons'] as List?)?.cast<String>() ?? [];
    if (next != null && reasons.any((r) => r.startsWith('Can donate again'))) {
      return Pill('From ${fmtDate(next)}', color: warnAmber);
    }
    return Pill(
      reasons.isEmpty ? 'Not available now' : reasons.first,
      color: Colors.grey.shade700,
    );
  }
}

class UrgencyPill extends StatelessWidget {
  const UrgencyPill(this.urgency, {super.key});
  final String? urgency;
  @override
  Widget build(BuildContext context) => switch (urgency) {
    'Critical' => const Pill('Critical', color: brandRed, filled: true),
    'Urgent' => const Pill('Urgent', color: brandRed),
    _ => const SizedBox.shrink(),
  };
}

class StatusPill extends StatelessWidget {
  const StatusPill(this.status, {super.key});
  final String? status;
  @override
  Widget build(BuildContext context) => switch (status) {
    'Fulfilled' => const Pill('Fulfilled', color: okGreen),
    'Cancelled' => Pill('Cancelled', color: Colors.grey.shade700),
    'Partially fulfilled' => const Pill('Partly received', color: warnAmber),
    _ => const Pill('Open', color: warnAmber),
  };
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.text,
    this.action,
  });
  final IconData icon;
  final String title;
  final String text;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 40, color: Colors.grey.shade500),
        const SizedBox(height: 12),
        Text(
          title,
          style: Theme.of(context).textTheme.titleMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 4),
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey.shade700),
        ),
        if (action != null) ...[const SizedBox(height: 16), action!],
      ],
    ),
  );
}

class ErrorRetry extends StatelessWidget {
  const ErrorRetry(this.error, this.onRetry, {super.key});
  final Object error;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => EmptyState(
    icon: Icons.cloud_off_outlined,
    title: 'Could not load',
    text: error.toString(),
    action: OutlinedButton.icon(
      onPressed: onRetry,
      icon: const Icon(Icons.refresh),
      label: const Text('Try again'),
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 8, 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// 4x2 grid of units in stock per blood group.
class StockGrid extends StatelessWidget {
  const StockGrid(this.stock, {super.key});
  final List stock;
  @override
  Widget build(BuildContext context) => GridView.count(
    crossAxisCount: 4,
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    padding: const EdgeInsets.symmetric(horizontal: 16),
    mainAxisSpacing: 8,
    crossAxisSpacing: 8,
    childAspectRatio: .95,
    children: [
      for (final s in stock.cast<Json>())
        Builder(
          builder: (context) {
            final units = (s['units'] as num?)?.toInt() ?? 0;
            final low = units <= 2;
            return Container(
              decoration: BoxDecoration(
                color: low
                    ? brandRed.withValues(alpha: .07)
                    : Theme.of(context).colorScheme.surface,
                border: Border.all(
                  color: low
                      ? brandRed.withValues(alpha: .35)
                      : Colors.grey.shade300,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.all(8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    s['blood_group'],
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  Text(
                    '$units',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: low ? brandRed : null,
                    ),
                  ),
                  Text(
                    units == 1 ? 'unit' : 'units',
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                  ),
                ],
              ),
            );
          },
        ),
    ],
  );
}

/// Card showing a donor someone can contact.
class DonorCard extends StatelessWidget {
  const DonorCard(
    this.d, {
    super.key,
    this.message,
    this.trailing,
    this.footer,
  });
  final Json d;
  final String? message;
  final Widget? trailing;
  final Widget? footer;
  @override
  Widget build(BuildContext context) {
    final phone = d['phone'] as String;
    final place = [
      d['district'],
      d['address'],
    ].where((e) => e != null && e.toString().isNotEmpty).join(', ');
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                GroupBadge(d['blood_group']),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    d['full_name'],
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '$place · ${d['age']} yrs · ${d['gender']}',
              style: TextStyle(color: Colors.grey.shade700),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                EligibilityPill(d),
                if (d['last_donation'] != null)
                  Text(
                    'Last gave: ${fmtDate(d['last_donation'])}',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                  ),
              ],
            ),
            if (message != null && message!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '"$message"',
                  style: const TextStyle(fontStyle: FontStyle.italic),
                ),
              ),
            Row(
              children: [
                Text(
                  phone,
                  style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Send SMS',
                  icon: const Icon(Icons.sms_outlined),
                  onPressed: () => smsPhone(
                    context,
                    phone,
                    'Namaste ${d['full_name']}, we need ${d['blood_group']} blood. Can you help? (via Blood Bank app)',
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => callPhone(context, phone),
                  icon: const Icon(Icons.call, size: 18),
                  label: const Text('Call'),
                ),
              ],
            ),
            if (footer != null) ...[
              const Divider(height: 14),
              Padding(
                padding: const EdgeInsets.only(right: 6, bottom: 2),
                child: footer!,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Privacy-first donor card: name initial, group and district only, until the donor accepts an ask.
class AskDonorCard extends StatelessWidget {
  const AskDonorCard(
    this.d, {
    super.key,
    this.requestId,
    required this.onChanged,
  });
  final Json d;
  final int? requestId;
  final VoidCallback onChanged;
  @override
  Widget build(BuildContext context) {
    final ask = d['ask'] as Json?;
    if (d['is_me'] == true) {
      return DonorCard(d, trailing: const Pill('You', color: okGreen));
    }
    if (d['contact'] == true) {
      return DonorCard(
        d,
        trailing: const Pill('Accepted', color: okGreen, filled: true),
      );
    }
    final status = ask?['status'];
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Row(
          children: [
            GroupBadge(d['blood_group']),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    d['full_name'],
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    d['district'] ?? '',
                    style: TextStyle(color: Colors.grey.shade700),
                  ),
                  const SizedBox(height: 4),
                  if (status == 'Pending')
                    const Pill('Asked · waiting for reply', color: warnAmber)
                  else if (status == 'Declined')
                    Pill('Not available', color: Colors.grey.shade700)
                  else
                    EligibilityPill(d),
                ],
              ),
            ),
            if (status == 'Pending')
              TextButton(
                onPressed: () async {
                  try {
                    await Session.I.delete('/api/asks/${ask!['id']}');
                    onChanged();
                  } catch (e) {
                    if (context.mounted) showMsg(context, e, error: true);
                  }
                },
                child: const Text('Cancel'),
              )
            else if (status == null)
              FilledButton.icon(
                onPressed: () async {
                  if (await askDonor(context, d, requestId: requestId)) {
                    onChanged();
                  }
                },
                icon: const Icon(Icons.send_outlined, size: 18),
                label: const Text('Ask'),
              ),
          ],
        ),
      ),
    );
  }
}

/// Send an "ask to donate". The donor's phone is shared only if they accept.
Future<bool> askDonor(BuildContext context, Json d, {int? requestId}) async {
  final s = Session.I;
  List<Json> mine = [];
  if (requestId == null) {
    try {
      mine =
          ((await s.get('/api/requests', {'mine': '1', 'status': 'active'}))
                  as List)
              .cast<Json>()
              .where(
                (r) => s
                    .compatibleFor(r['blood_group'])
                    .contains(d['blood_group']),
              )
              .toList();
    } catch (_) {}
  }
  if (!context.mounted) return false;
  int? linked = requestId ?? (mine.isNotEmpty ? mine.first['id'] as int : null);
  final msg = TextEditingController();
  String? error;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text('Ask ${d['full_name']} to donate'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (requestId == null && mine.isNotEmpty) ...[
                DropdownButtonFormField<int?>(
                  initialValue: linked,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'For which request?',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final r in mine)
                      DropdownMenuItem(
                        value: r['id'] as int,
                        child: Text(
                          '${r['blood_group']} · ${r['hospital']}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    const DropdownMenuItem(
                      value: null,
                      child: Text('No request – write a message'),
                    ),
                  ],
                  onChanged: (v) => set(() => linked = v),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: msg,
                maxLines: 3,
                maxLength: 500,
                decoration: InputDecoration(
                  labelText: linked == null
                      ? 'Message *'
                      : 'Message (optional)',
                  hintText: 'e.g. My father needs blood at Bir Hospital, Kathmandu today',
                  border: const OutlineInputBorder(),
                  errorText: error,
                ),
              ),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: brandRed.withValues(alpha: .06),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.lock_outline, size: 18, color: brandRed),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'The donor sees your name and message. Phone numbers are shared only if they accept.',
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (linked == null && msg.text.trim().length < 10) {
                set(() => error = 'Say where and when blood is needed');
                return;
              }
              Navigator.pop(c, true);
            },
            child: const Text('Send ask'),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return false;
  try {
    await s.post('/api/donors/${d['id']}/ask', {
      'request_id': linked,
      'message': msg.text.trim(),
    });
    if (context.mounted) {
      showMsg(
        context,
        'Ask sent. You will see ${d['full_name']}\'s number here if they accept.',
      );
    }
    return true;
  } catch (e) {
    if (context.mounted) showMsg(context, e, error: true);
    return false;
  }
}

/// Card summarising a blood request.
class RequestCard extends StatelessWidget {
  const RequestCard(this.r, {super.key, this.onTap});
  final Json r;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final units = (r['units'] as num).toInt();
    final got = (r['received'] as num?)?.toInt() ?? 0;
    final active =
        r['status'] == 'Open' || r['status'] == 'Partially fulfilled';
    final critical = active && r['urgency'] == 'Critical';
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: critical ? brandRed : Colors.grey.shade300,
          width: critical ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Opacity(
          opacity: active ? 1 : .6,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 52,
                  child: Text(
                    r['blood_group'],
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: brandRed,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '$units unit${units == 1 ? '' : 's'} · ${r['component']}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          UrgencyPill(r['urgency']),
                          if (!active || got > 0) StatusPill(r['status']),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${r['hospital']}, ${r['district']}',
                        style: TextStyle(color: Colors.grey.shade800),
                      ),
                      Text(
                        [
                          'For ${r['patient_name']}',
                          if (r['needed_by'] != null)
                            'by ${fmtDate(r['needed_by'])}',
                          timeAgo(r['created_at']),
                        ].join(' · '),
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade700,
                        ),
                      ),
                      if (active) ...[
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: units == 0
                                ? 0
                                : (got / units).clamp(0, 1).toDouble(),
                            minHeight: 5,
                            color: okGreen,
                            backgroundColor: Colors.grey.shade200,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '$got of $units received${(r['responses'] ?? 0) > 0 ? ' · ${r['responses']} donor${r['responses'] == 1 ? '' : 's'} offered' : ''}',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade700,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (onTap != null) const Icon(Icons.chevron_right),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Lets the user choose one of the 8 blood groups.
class GroupPicker extends StatelessWidget {
  const GroupPicker({super.key, required this.value, required this.onChanged});
  final String? value;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) {
    final groups = Session.I.groups;
    return GridView.count(
      crossAxisCount: 4,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 1.6,
      children: [
        for (final g in groups)
          Material(
            color: value == g
                ? brandRed
                : Theme.of(context).colorScheme.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(
                color: value == g ? brandRed : Colors.grey.shade300,
              ),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => onChanged(g),
              child: Center(
                child: Text(
                  g,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: value == g ? Colors.white : null,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Small helper for screens that load data once and can refresh.
/// With [cacheKey], the last loaded data shows instantly (and offline) while fresh data loads.
class Loader<T> extends StatefulWidget {
  const Loader({
    super.key,
    required this.load,
    required this.builder,
    this.cacheKey,
  });
  final Future<T> Function() load;
  final String? cacheKey;
  final Widget Function(
    BuildContext context,
    T data,
    Future<void> Function() reload,
  )
  builder;
  @override
  State<Loader<T>> createState() => _LoaderState<T>();
}

class _LoaderState<T> extends State<Loader<T>> {
  T? data;
  Object? error;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    final k = widget.cacheKey;
    if (k != null) {
      try {
        data = Session.I.cached(k) as T?;
      } catch (_) {
        data = null;
      }
    }
    reload();
  }

  Future<void> reload() async {
    setState(() {
      error = null;
      loading = true;
    });
    try {
      final d = await widget.load();
      if (widget.cacheKey != null) Session.I.saveCache(widget.cacheKey!, d);
      if (mounted) {
        setState(() {
          data = d;
          loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e;
          loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading && data == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (error != null && data == null) return ErrorRetry(error!, reload);
    return Column(
      children: [
        if (loading) const LinearProgressIndicator(minHeight: 2),
        if (!loading && error != null)
          Material(
            color: warnAmber.withValues(alpha: .12),
            child: InkWell(
              onTap: reload,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.cloud_off_outlined,
                      size: 18,
                      color: warnAmber,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Showing saved info. Tap to try again.',
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                    const Icon(Icons.refresh, size: 18, color: warnAmber),
                  ],
                ),
              ),
            ),
          ),
        Expanded(child: widget.builder(context, data as T, reload)),
      ],
    );
  }
}

/// Shows "new version available" once per app start when the website has a newer APK.
class UpdateBanner extends StatefulWidget {
  const UpdateBanner({super.key});
  static Future<String?>? _check;
  @override
  State<UpdateBanner> createState() => _UpdateBannerState();
}

class _UpdateBannerState extends State<UpdateBanner> {
  static bool dismissed = false;
  @override
  Widget build(BuildContext context) {
    if (dismissed) return const SizedBox.shrink();
    return FutureBuilder<String?>(
      future: UpdateBanner._check ??= Session.I.checkUpdate(),
      builder: (context, snap) {
        final v = snap.data;
        if (v == null) return const SizedBox.shrink();
        return Card(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          color: okGreen.withValues(alpha: .08),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: okGreen.withValues(alpha: .4)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
            child: Row(
              children: [
                const Icon(Icons.system_update_outlined, color: okGreen),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Version $v is ready. You have $appVersion.',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton(
                  onPressed: () => installUpdate(context),
                  child: const Text('Update'),
                ),
                IconButton(
                  tooltip: 'Hide',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => setState(() => dismissed = true),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
