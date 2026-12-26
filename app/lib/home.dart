import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'forms.dart';
import 'role.dart';
import 'screens.dart';
import 'widgets.dart';

/// Home: what matters right now for a patient's family, a donor, or both.
class HomeTab extends StatelessWidget {
  const HomeTab({super.key, required this.onGo});
  final ValueChanged<String> onGo;

  Future<List> _load() async {
    final s = Session.I;
    final me = await s.get('/api/me') as Json;
    final hasDonor = me['donor'] != null;
    final out = await Future.wait([
      s.get('/api/stats'),
      s.findsBlood
          ? s.get('/api/requests', {'mine': '1', 'status': 'all'})
          : Future.value([]),
      s.donates && hasDonor
          ? s.get('/api/requests', {'status': 'active', 'for_me': '1'})
          : s.get('/api/requests', {'status': 'active'}),
    ]);
    return [me, ...out];
  }

  @override
  Widget build(BuildContext context) {
    final s = Session.I;
    return Loader<List>(
      cacheKey: 'home:${s.viewMode}',
      load: _load,
      builder: (context, data, reload) {
        final me = data[0] as Json;
        final stats = data[1] as Json;
        final mine = (data[2] as List).cast<Json>();
        final myIds = mine.map((r) => r['id']).toSet();
        final needs = (data[3] as List)
            .cast<Json>()
            .where((r) => !myIds.contains(r['id']))
            .toList();
        final donor = me['donor'] as Json?;
        s.myGroup = donor?['blood_group'] as String?;
        final confirm = (me['confirm'] as List? ?? []).cast<Json>();
        final myActive = mine
            .where(
              (r) =>
                  r['status'] == 'Open' || r['status'] == 'Partially fulfilled',
            )
            .toList();
        final firstName = (s.user?['full_name'] ?? '')
            .toString()
            .split(' ')
            .first;

        Future<void> open(Json r) async {
          await openRequest(context, r['id'] as int);
          reload();
        }

        return RefreshIndicator(
          onRefresh: reload,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 28),
            children: [
              const UpdateBanner(),
              _Header(name: firstName, onMode: () => onGo('profile')),
              for (final c in confirm)
                _ConfirmCard(
                  c,
                  onTap: () async {
                    await openRequest(context, c['request_id'] as int);
                    reload();
                  },
                ),
              AsksCard(me['asks'] as Json?, onReturn: reload),

              // ---------- family / patient ----------
              if (s.findsBlood) ...[
                if (myActive.isEmpty)
                  _NeedBloodCard(
                    onTap: () async {
                      await newRequest(context);
                      reload();
                    },
                  )
                else ...[
                  SectionTitle(
                    'Your requests',
                    trailing: TextButton.icon(
                      onPressed: () async {
                        await newRequest(context);
                        reload();
                      },
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('New'),
                    ),
                  ),
                  for (final r in myActive)
                    RequestCard(r, onTap: () => open(r)),
                ],
              ],

              // ---------- donor ----------
              if (s.donates) ...[
                if (donor == null)
                  _BecomeDonorCard(onDone: reload)
                else
                  _DonorStatusCard(
                    donor,
                    donations: (me['history'] as List).length,
                    onChanged: reload,
                  ),
                SectionTitle(
                  donor == null
                      ? 'People who need blood'
                      : 'People who need your blood',
                  trailing: TextButton(
                    onPressed: () => onGo('requests'),
                    child: const Text('See all'),
                  ),
                ),
                if (needs.isEmpty)
                  EmptyState(
                    icon: Icons.favorite_border,
                    title:
                        'No one needs ${donor == null ? 'blood' : 'your blood group'} right now',
                    text:
                        'We will send you an alert when someone near you does.',
                  )
                else
                  for (final r in needs.take(5))
                    RequestCard(r, onTap: () => open(r)),
              ],

              // patients only see the others' requests further down
              if (!s.donates && needs.isNotEmpty) ...[
                const SectionTitle('Others who need blood'),
                for (final r in needs.take(3))
                  RequestCard(r, onTap: () => open(r)),
              ],

              const SectionTitle('Blood bank today'),
              _StatsRow(stats),
              const SizedBox(height: 10),
              StockGrid(stats['stock'] as List),
            ],
          ),
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.name, required this.onMode});
  final String name;
  final VoidCallback onMode;

  @override
  Widget build(BuildContext context) {
    final m = Session.I.viewMode;
    final sub = Session.I.isAdmin
        ? 'Blood bank staff'
        : switch (m) {
            'patient' => 'Find blood for a patient',
            'donor' => 'Thank you for being a donor',
            _ => 'Request blood or donate',
          };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.isEmpty ? 'Namaste' : 'Namaste, $name',
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Text(sub, style: TextStyle(color: Colors.grey.shade700)),
              ],
            ),
          ),
          if (!Session.I.isAdmin)
            ActionChip(
              avatar: Icon(modeIcons[m], size: 16, color: brandRed),
              label: Text(modeTitles[m]!),
              onPressed: onMode,
              shape: const StadiumBorder(),
              side: BorderSide(color: brandRed.withValues(alpha: .3)),
              backgroundColor: Colors.white,
            ),
        ],
      ),
    );
  }
}

class _ConfirmCard extends StatelessWidget {
  const _ConfirmCard(this.c, {required this.onTap});
  final Json c;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final donorSide = c['side'] == 'donor';
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7E6),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFF2C46D)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.help_outline, color: warnAmber),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      donorSide
                          ? 'Did you donate for ${c['patient_name']}?'
                          : '${c['donor_name']} says they donated',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      donorSide
                          ? 'The family says you gave blood at ${c['hospital']}. Confirm so it is counted.'
                          : 'For ${c['patient_name']} at ${c['hospital']}. Please confirm it.',
                      style: TextStyle(color: Colors.grey.shade800, height: 1.3),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: onTap,
              icon: const Icon(Icons.arrow_forward, size: 18),
              label: Text(donorSide ? 'Answer' : 'Confirm'),
              style: TextButton.styleFrom(foregroundColor: warnAmber),
            ),
          ),
        ],
      ),
    );
  }
}

class _NeedBloodCard extends StatelessWidget {
  const _NeedBloodCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Material(
        color: brandRed,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Need blood?',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Post a request. Every matching donor near you gets an alert on their phone straight away.',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: .92),
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(30),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.add, color: brandRed, size: 18),
                            SizedBox(width: 6),
                            Text(
                              'Request blood',
                              style: TextStyle(
                                color: brandRed,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Icon(
                  Icons.notifications_active_outlined,
                  size: 54,
                  color: Colors.white.withValues(alpha: .25),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BecomeDonorCard extends StatelessWidget {
  const _BecomeDonorCard({required this.onDone});
  final Future<void> Function() onDone;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: brandRed.withValues(alpha: .35)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Row(
              children: [
                Icon(
                  Icons.volunteer_activism_outlined,
                  color: brandRed,
                  size: 28,
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Finish your donor profile',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Add your blood group and district so you get alerts when someone near you needs your blood. One donation can save up to 3 lives.',
              style: TextStyle(color: Colors.grey.shade700, height: 1.35),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () async {
                final ok = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(builder: (_) => const DonorFormScreen()),
                );
                if (ok == true) {
                  if (context.mounted) {
                    showMsg(context, 'Thank you for registering as a donor!');
                  }
                  await onDone();
                }
              },
              child: const Text('Add donor details'),
            ),
          ],
        ),
      ),
    );
  }
}

class _DonorStatusCard extends StatelessWidget {
  const _DonorStatusCard(
    this.d, {
    required this.donations,
    required this.onChanged,
  });
  final Json d;
  final int donations;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) {
    final eligible = d['eligible'] == true;
    final available = d['available'] == true;
    final (color, title, text) = !available
        ? (
            Colors.grey.shade700,
            'You are hidden',
            'Turn on to get alerts and show in donor search.',
          )
        : eligible
        ? (
            okGreen,
            'You can donate today',
            'We alert you when someone near you needs ${d['blood_group']} blood.',
          )
        : (
            warnAmber,
            'Resting until ${fmtDate(d['next_eligible'])}',
            'Thank you! Your body needs time after a donation.',
          );
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 10, 10),
        child: Column(
          children: [
            Row(
              children: [
                GroupBadge(d['blood_group'], size: 20),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        text,
                        style: TextStyle(
                          color: Colors.grey.shade700,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 22),
            Row(
              children: [
                const Icon(Icons.favorite, color: brandRed, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    donations == 0
                        ? 'No donations recorded yet'
                        : 'Donated $donations time${donations == 1 ? '' : 's'}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const Text('Available'),
                Switch(
                  value: available,
                  onChanged: (v) async {
                    try {
                      await Session.I.patch('/api/me/donor/availability', {
                        'available': v,
                      });
                      await onChanged();
                    } catch (e) {
                      if (context.mounted) showMsg(context, e, error: true);
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow(this.stats);
  final Json stats;

  @override
  Widget build(BuildContext context) {
    Widget cell(Object v, String label, IconData icon) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFECE7E3)),
        ),
        child: Column(
          children: [
            Icon(icon, size: 18, color: brandRed),
            const SizedBox(height: 4),
            Text(
              '$v',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700),
            ),
          ],
        ),
      ),
    );
    const gap = SizedBox(width: 8);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          cell(stats['donors'], 'donors', Icons.people_outline),
          gap,
          cell(stats['open_requests'], 'need blood', Icons.campaign_outlined),
          gap,
          cell(stats['donations'], 'donations', Icons.water_drop_outlined),
          gap,
          cell(stats['fulfilled'], 'helped', Icons.favorite_border),
        ],
      ),
    );
  }
}
