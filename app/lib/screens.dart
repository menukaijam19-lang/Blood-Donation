import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import 'api.dart';
import 'forms.dart';
import 'google_login.dart';
import 'push.dart';
import 'update.dart';
import 'widgets.dart';

// ===================== Login / sign up =====================
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final name = TextEditingController(),
      phone = TextEditingController(),
      pass = TextEditingController();
  bool signup = false, busy = false, hide = true;
  String? error;

  Future<void> google() async {
    setState(() {
      error = null;
      busy = true;
    });
    try {
      await continueWithGoogle(context);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit() async {
    setState(() => error = null);
    if (!_form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      if (signup) {
        await Session.I.register(
          name.text.trim(),
          phone.text.trim(),
          pass.text,
        );
      } else {
        await Session.I.login(phone.text.trim(), pass.text);
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.water_drop, color: brandRed, size: 56),
                    const SizedBox(height: 8),
                    Text(
                      'Blood Bank',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Give blood. Find blood fast.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey.shade700),
                    ),
                    const SizedBox(height: 28),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('Log in')),
                        ButtonSegment(
                          value: true,
                          label: Text('Create account'),
                        ),
                      ],
                      selected: {signup},
                      onSelectionChanged: (s) => setState(() {
                        signup = s.first;
                        error = null;
                      }),
                    ),
                    const SizedBox(height: 20),
                    if (signup) ...[
                      TextFormField(
                        controller: name,
                        decoration: field('Full name'),
                        textCapitalization: TextCapitalization.words,
                        validator: requiredField,
                        autofillHints: const [AutofillHints.name],
                      ),
                      const SizedBox(height: 14),
                    ],
                    TextFormField(
                      controller: phone,
                      decoration: field('Phone number', hint: '98XXXXXXXX'),
                      keyboardType: TextInputType.phone,
                      validator: phoneCheck,
                      autofillHints: const [AutofillHints.telephoneNumber],
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: pass,
                      obscureText: hide,
                      decoration: field(
                        'Password',
                        suffix: IconButton(
                          tooltip: hide ? 'Show password' : 'Hide password',
                          icon: Icon(
                            hide
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: () => setState(() => hide = !hide),
                        ),
                      ),
                      validator: (v) => (v == null || v.length < 6)
                          ? 'At least 6 characters'
                          : null,
                      onFieldSubmitted: (_) => submit(),
                    ),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          error!,
                          style: const TextStyle(color: brandRed),
                        ),
                      ),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: busy ? null : submit,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                      ),
                      child: busy
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(signup ? 'Create account' : 'Log in'),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Row(
                        children: [
                          const Expanded(child: Divider()),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Text(
                              'or',
                              style: TextStyle(color: Colors.grey.shade600),
                            ),
                          ),
                          const Expanded(child: Divider()),
                        ],
                      ),
                    ),
                    GoogleButton(onPressed: busy ? null : google),
                    if (!signup)
                      TextButton(
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (c) => AlertDialog(
                            title: const Text('Forgot your password?'),
                            content: const Text(
                              'Call or visit the blood bank and give the staff your phone number. '
                              'They will give you a temporary password.\n\nLog in with it, then set a new one in Profile → Change password.',
                            ),
                            actions: [
                              FilledButton(
                                onPressed: () => Navigator.pop(c),
                                child: const Text('Got it'),
                              ),
                            ],
                          ),
                        ),
                        child: const Text('Forgot password?'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ===================== Shell with bottom navigation =====================
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int tab = 0;
  final keys = List.generate(5, (_) => UniqueKey());

  void go(int i) => setState(() {
    tab = i;
    keys[i] = UniqueKey();
  });

  @override
  void initState() {
    super.initState();
    Push.I.onOpen = _openFromNotification;
    final p = Push.I.pending;
    if (p != null) {
      Push.I.pending = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _openFromNotification(p));
    }
  }

  @override
  void dispose() {
    if (Push.I.onOpen == _openFromNotification) Push.I.onOpen = null;
    super.dispose();
  }

  void _openFromNotification(Map<String, dynamic> data) {
    if (!mounted) return;
    switch (data['type']) {
      case 'ask':
        openAsks();
      case 'ask_sent':
        openAsks(sent: true);
      case 'request':
        final id = int.tryParse('${data['request_id']}');
        if (id != null) openRequest(context, id);
    }
  }

  Future<void> openAsks({bool sent = false}) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => AsksScreen(startOnSent: sent)),
    );
    go(tab);
  }

  @override
  Widget build(BuildContext context) {
    final admin = Session.I.isAdmin;
    final pages = [
      HomeTab(key: keys[0], onGo: go),
      FindTab(key: keys[1]),
      RequestsTab(key: keys[2]),
      ProfileTab(key: keys[3]),
      if (admin) AdminTab(key: keys[4]),
    ];
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 52,
        titleSpacing: 0,
        leading: Builder(
          builder: (c) => IconButton(
            icon: const Icon(Icons.menu),
            tooltip: 'Menu',
            onPressed: () => Scaffold.of(c).openDrawer(),
          ),
        ),
        title: const Row(
          children: [
            Icon(Icons.water_drop, color: brandRed, size: 22),
            SizedBox(width: 6),
            Text('Blood Bank', style: TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.forum_outlined),
            tooltip: 'Donation asks',
            onPressed: openAsks,
          ),
        ],
      ),
      drawer: AppDrawer(
        tab: tab,
        onGo: go,
        shell: context,
        onAsks: openAsks,
      ),
      body: IndexedStack(index: tab, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: go,
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Home',
          ),
          const NavigationDestination(
            icon: Icon(Icons.search),
            label: 'Find donors',
          ),
          const NavigationDestination(
            icon: Icon(Icons.campaign_outlined),
            selectedIcon: Icon(Icons.campaign),
            label: 'Requests',
          ),
          const NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Profile',
          ),
          if (admin)
            const NavigationDestination(
              icon: Icon(Icons.inventory_2_outlined),
              selectedIcon: Icon(Icons.inventory_2),
              label: 'Bank',
            ),
        ],
      ),
    );
  }
}

// ---------- Drawer ----------
class AppDrawer extends StatelessWidget {
  const AppDrawer({
    super.key,
    required this.tab,
    required this.onGo,
    required this.shell,
    required this.onAsks,
  });
  final int tab;
  final ValueChanged<int> onGo;

  final BuildContext shell;
  final VoidCallback onAsks;

  @override
  Widget build(BuildContext context) {
    final s = Session.I;
    final name = (s.user?['full_name'] ?? '').toString();
    final phone = (s.user?['phone'] ?? '').toString();

    Widget item(
      IconData icon,
      String label, {
      int? goTo,
      VoidCallback? onTap,
      Widget? subtitle,
      Color? color,
    }) {
      final selected = goTo != null && goTo == tab;
      return ListTile(
        dense: true,
        leading: Icon(icon, color: color),
        title: Text(
          label,
          style: TextStyle(
            fontSize: 15,
            color: color,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        subtitle: subtitle,
        selected: selected,
        selectedColor: brandRed,
        selectedTileColor: brandRed.withValues(alpha: .08),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        onTap: () {
          Navigator.pop(context);
          if (goTo != null) {
            onGo(goTo);
          } else {
            onTap?.call();
          }
        },
      );
    }

    Widget section(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 11,
          letterSpacing: .6,
          fontWeight: FontWeight.w700,
          color: Colors.grey.shade600,
        ),
      ),
    );

    return Drawer(
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(right: Radius.circular(12)),
      ),
      child: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: brandRed,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: Colors.white,
                    child: s.myGroup != null
                        ? Text(
                            s.myGroup!,
                            style: const TextStyle(
                              color: brandRed,
                              fontWeight: FontWeight.w800,
                            ),
                          )
                        : const Icon(Icons.water_drop, color: brandRed),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name.isEmpty ? 'Blood Bank' : name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            phone,
                            if (s.isAdmin) 'Staff',
                            if (s.myGroup != null) 'Donor',
                          ].where((x) => x.isNotEmpty).join(' · '),
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: .85),
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                children: [
                  section('Menu'),
                  item(Icons.home_outlined, 'Home', goTo: 0),
                  item(Icons.search, 'Find donors', goTo: 1),
                  item(Icons.campaign_outlined, 'Blood requests', goTo: 2),
                  item(
                    Icons.add_circle_outline,
                    'I need blood',
                    color: brandRed,
                    onTap: () => newRequest(shell),
                  ),
                  item(
                    Icons.forum_outlined,
                    'Donation asks',
                    subtitle: const Text('Asks you received and sent'),
                    onTap: onAsks,
                  ),
                  item(Icons.person_outline, 'My profile', goTo: 3),
                  if (s.isAdmin)
                    item(
                      Icons.inventory_2_outlined,
                      'Blood bank (staff)',
                      goTo: 4,
                    ),
                  section('Settings and help'),
                  item(
                    Icons.notifications_outlined,
                    'Notifications',
                    subtitle: FutureBuilder<bool?>(
                      future: Push.I.enabled(),
                      builder: (c, snap) => Text(
                        switch (snap.data) {
                          true => 'On: you get asks in the notification bar',
                          false => 'Off: tap to turn on',
                          null => 'Not available in this version',
                        },
                      ),
                    ),
                    onTap: () => enableNotifications(shell),
                  ),
                  item(
                    Icons.info_outline,
                    'Who can donate?',
                    onTap: () => showDonorRules(shell),
                  ),
                  item(
                    Icons.shield_outlined,
                    'Your privacy',
                    onTap: () => showPrivacy(shell),
                  ),
                  item(
                    Icons.share_outlined,
                    'Invite friends',
                    onTap: () => shareText(
                      'Join me on the free Blood Bank app. Register as a donor or find blood fast: $siteUrl',
                      subject: 'Blood Bank app',
                    ),
                  ),
                  item(
                    Icons.play_circle_outline,
                    'Website and how-to video',
                    onTap: () => openSite(shell),
                  ),
                  item(
                    Icons.system_update_outlined,
                    'Update app',
                    subtitle: Text('You have version $appVersion'),
                    onTap: () => checkForUpdates(shell),
                  ),
                  const Divider(height: 24),
                  item(
                    Icons.logout,
                    'Log out',
                    color: brandRed,
                    onTap: () async {
                      if (await confirmDialog(
                        shell,
                        title: 'Log out?',
                        body: 'You will need your phone and password to log in again.',
                        action: 'Log out',
                      )) {
                        s.logout();
                      }
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> enableNotifications(BuildContext context) async {
  final on = await Push.I.enabled();
  if (!context.mounted) return;
  if (on == null) {
    showMsg(context, 'Update the app to get notifications', error: true);
    return;
  }
  final ok = await Push.I.register();
  if (!context.mounted) return;
  showMsg(
    context,
    ok
        ? 'Notifications are on. You will see new asks in the notification bar.'
        : 'Notifications are blocked. Open phone Settings > Apps > Blood Bank > Notifications and turn them on.',
    error: !ok,
  );
}

Future<void> openRequest(BuildContext context, int id) => Navigator.push(
  context,
  MaterialPageRoute(builder: (_) => RequestDetailScreen(id: id)),
);

Future<void> newRequest(BuildContext context, {String? group}) async {
  final id = await Navigator.push<int>(
    context,
    MaterialPageRoute(builder: (_) => RequestFormScreen(group: group)),
  );
  if (id != null && context.mounted) {
    showMsg(
      context,
      'Request posted. Ask the donors below, and share it so more people see it.',
    );
    await openRequest(context, id);
  }
}

// ===================== Home =====================
class HomeTab extends StatelessWidget {
  const HomeTab({super.key, required this.onGo});
  final ValueChanged<int> onGo;

  @override
  Widget build(BuildContext context) {
    final s = Session.I;
    return Loader<List>(
      cacheKey: 'home',
      load: () => Future.wait([
        s.get('/api/stats'),
        s.get('/api/requests', {'status': 'active'}),
        s.get('/api/me'),
      ]),
      builder: (context, data, reload) {
        final stats = data[0] as Json,
            reqs = (data[1] as List).cast<Json>(),
            me = data[2] as Json;
        final donor = me['donor'] as Json?;
        s.myGroup = donor?['blood_group'] as String?;
        final firstName = (s.user?['full_name'] ?? '')
            .toString()
            .split(' ')
            .first;
        return RefreshIndicator(
          onRefresh: reload,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              const UpdateBanner(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Row(
                  children: [
                    const Icon(Icons.water_drop, color: brandRed),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Namaste, $firstName',
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: _ActionCard(
                        icon: Icons.local_hospital_outlined,
                        title: 'I need blood',
                        text: 'Post a request and reach donors',
                        primary: true,
                        onTap: () async {
                          await newRequest(context);
                          reload();
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _ActionCard(
                        icon: Icons.volunteer_activism_outlined,
                        title: donor == null
                            ? 'Become a donor'
                            : 'I can donate',
                        text: donor == null
                            ? 'Register in 1 minute'
                            : (donor['eligible'] == true
                                  ? 'See who needs blood'
                                  : 'Eligible from ${fmtDate(donor['next_eligible'])}'),
                        onTap: () async {
                          if (donor == null) {
                            final ok = await Navigator.push<bool>(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const DonorFormScreen(),
                              ),
                            );
                            if (ok == true && context.mounted) {
                              showMsg(
                                context,
                                'Thank you for registering as a donor!',
                              );
                              reload();
                            }
                          } else {
                            onGo(2);
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Row(
                  children: [
                    _Stat('${stats['donors']}', 'donors'),
                    _Stat('${stats['eligible']}', 'can give now'),
                    _Stat('${stats['open_requests']}', 'need blood'),
                    _Stat('${stats['fulfilled']}', 'helped'),
                  ],
                ),
              ),
              _AsksCard(me['asks'] as Json?, onReturn: reload),
              const SectionTitle('Blood in stock'),
              StockGrid(stats['stock'] as List),
              SectionTitle(
                'People who need blood',
                trailing: TextButton(
                  onPressed: () => onGo(2),
                  child: const Text('See all'),
                ),
              ),
              if (reqs.isEmpty)
                const EmptyState(
                  icon: Icons.favorite_border,
                  title: 'No one is waiting right now',
                  text: 'New requests will appear here.',
                )
              else
                for (final r in reqs.take(5))
                  RequestCard(
                    r,
                    onTap: () async {
                      await openRequest(context, r['id']);
                      reload();
                    },
                  ),
            ],
          ),
        );
      },
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.icon,
    required this.title,
    required this.text,
    required this.onTap,
    this.primary = false,
  });
  final IconData icon;
  final String title, text;
  final VoidCallback onTap;
  final bool primary;
  @override
  Widget build(BuildContext context) => Material(
    color: primary ? brandRed : Theme.of(context).colorScheme.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: primary ? brandRed : Colors.grey.shade300),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        height: 130,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: primary ? Colors.white : brandRed, size: 28),
            const Spacer(),
            Text(
              title,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 16,
                color: primary ? Colors.white : null,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                color: primary
                    ? Colors.white.withValues(alpha: .9)
                    : Colors.grey.shade700,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label);
  final String value, label;
  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      children: [
        Text(
          value,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        Text(
          label,
          style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
          textAlign: TextAlign.center,
        ),
      ],
    ),
  );
}

// ===================== Find donors =====================
class FindTab extends StatefulWidget {
  const FindTab({super.key});
  @override
  State<FindTab> createState() => _FindTabState();
}

class _FindTabState extends State<FindTab> {
  String? group;
  bool eligibleOnly = true;
  final district = TextEditingController();
  Future<List>? future;

  void search() {
    if (group == null) return;
    setState(() {
      future = Session.I
          .get('/api/donors', {
            'group': group!,
            'compatible': '1',
            'eligible': eligibleOnly ? '1' : '',
            'district': district.text.trim(),
          })
          .then((v) => v as List);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Find donors',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                "Choose the patient's blood group. We show every donor whose blood is safe for them. "
                "To protect donors, phone numbers are shared only when a donor accepts your ask.",
                style: TextStyle(color: Colors.grey.shade700),
              ),
              const SizedBox(height: 14),
              GroupPicker(
                value: group,
                onChanged: (g) {
                  group = g;
                  search();
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: district,
                decoration: field(
                  'District (optional)',
                  suffix: IconButton(
                    icon: const Icon(Icons.search),
                    tooltip: 'Search',
                    onPressed: search,
                  ),
                ),
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => search(),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Only donors who can give today'),
                value: eligibleOnly,
                onChanged: (v) {
                  eligibleOnly = v;
                  search();
                },
              ),
            ],
          ),
        ),
        if (group != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '$group patient can receive from',
                  style: TextStyle(color: Colors.grey.shade700),
                ),
                for (final g in Session.I.compatibleFor(group!))
                  GroupBadge(g, size: 12),
              ],
            ),
          ),
        if (future == null)
          const EmptyState(
            icon: Icons.bloodtype_outlined,
            title: 'Pick a blood group',
            text: 'Donors who can help will show up here. Ask them to donate in one tap.',
          )
        else
          FutureBuilder<List>(
            future: future,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snap.hasError) return ErrorRetry(snap.error!, search);
              final list = snap.data!.cast<Json>();
              if (list.isEmpty) {
                return EmptyState(
                  icon: Icons.person_search_outlined,
                  title: 'No donors found',
                  text: 'Try without the district, or include donors who cannot give today. You can also post a request.',
                  action: FilledButton(
                    onPressed: () => newRequest(context, group: group),
                    child: const Text('Post a request'),
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionTitle(
                    '${list.length} donor${list.length == 1 ? '' : 's'} found',
                  ),
                  for (final d in list)
                    Session.I.isAdmin
                        ? DonorCard(d)
                        : AskDonorCard(d, onChanged: search),
                ],
              );
            },
          ),
      ],
    );
  }
}

// ===================== Requests =====================
class RequestsTab extends StatefulWidget {
  const RequestsTab({super.key});
  @override
  State<RequestsTab> createState() => _RequestsTabState();
}

class _RequestsTabState extends State<RequestsTab> {
  String view = 'active';
  int version = 0;
  bool forMe = false;

  @override
  Widget build(BuildContext context) {
    final myGroup = Session.I.myGroup;
    final mineOnly = forMe && myGroup != null && view == 'active';
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await newRequest(context);
          setState(() => version++);
        },
        icon: const Icon(Icons.add),
        label: const Text('Request blood'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Blood requests',
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'active', label: Text('Active')),
                ButtonSegment(value: 'mine', label: Text('My requests')),
                ButtonSegment(value: 'all', label: Text('All')),
              ],
              selected: {view},
              onSelectionChanged: (s) => setState(() => view = s.first),
            ),
          ),
          if (view == 'active' && myGroup != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FilterChip(
                  label: Text('Where my $myGroup blood can help'),
                  selected: forMe,
                  onSelected: (v) => setState(() => forMe = v),
                ),
              ),
            ),
          const SizedBox(height: 8),
          Expanded(
            child: Loader<List>(
              key: ValueKey('$view$version$mineOnly'),
              cacheKey: 'requests:$view:$mineOnly',
              load: () async => await Session.I.get(
                '/api/requests',
                view == 'mine'
                    ? {'mine': '1', 'status': 'all'}
                    : {'status': view, if (mineOnly) 'for_me': '1'},
              ) as List,
              builder: (context, data, reload) {
                final list = data.cast<Json>();
                return RefreshIndicator(
                  onRefresh: reload,
                  child: list.isEmpty
                      ? ListView(
                          children: [
                            EmptyState(
                              icon: Icons.campaign_outlined,
                              title: view == 'mine'
                                  ? 'You have not posted any request'
                                  : mineOnly
                                  ? 'No one needs your blood group right now'
                                  : 'No requests right now',
                              text: view == 'mine'
                                  ? 'When a patient needs blood, post a request and donors can offer to help.'
                                  : mineOnly
                                  ? 'Thank you for being ready. Turn off the filter to see all requests.'
                                  : 'New requests will appear here.',
                            ),
                          ],
                        )
                      : ListView(
                          padding: const EdgeInsets.only(bottom: 90),
                          children: [
                            for (final r in list)
                              RequestCard(
                                r,
                                onTap: () async {
                                  await openRequest(context, r['id']);
                                  reload();
                                },
                              ),
                          ],
                        ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class RequestDetailScreen extends StatefulWidget {
  const RequestDetailScreen({super.key, required this.id});
  final int id;
  @override
  State<RequestDetailScreen> createState() => _RequestDetailScreenState();
}

class _RequestDetailScreenState extends State<RequestDetailScreen> {
  int version = 0;
  void refresh() => setState(() => version++);

  Future<void> respond(Json r) async {
    final msg = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Offer to donate'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${r['contact_name']} will see your name and phone number and can call you.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: msg,
              decoration: field(
                'Message (optional)',
                hint: 'e.g. I can reach the hospital in 1 hour',
              ),
              maxLines: 2,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Offer to donate'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Session.I.post('/api/requests/${r['id']}/respond', {
        'message': msg.text.trim(),
      });
      if (mounted) {
        showMsg(
          context,
          'Thank you! You can also call ${r['contact_name']} now.',
        );
      }
      refresh();
    } catch (e) {
      if (mounted) showMsg(context, e, error: true);
    }
  }

  Future<void> act(Future<void> Function() f, String done) async {
    try {
      await f();
      if (mounted) showMsg(context, done);
      refresh();
    } catch (e) {
      if (mounted) showMsg(context, e, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Session.I;
    return Scaffold(
      appBar: AppBar(title: const Text('Blood request')),
      body: Loader<Json>(
        key: ValueKey(version),
        cacheKey: 'req:${widget.id}',
        load: () async => await s.get('/api/requests/${widget.id}') as Json,
        builder: (context, r, reload) {
          final active =
              r['status'] == 'Open' || r['status'] == 'Partially fulfilled';
          final owner = r['is_owner'] == true;
          final responders = (r['responders'] as List?)?.cast<Json>() ?? [];
          final matches = (r['matches'] as List?)?.cast<Json>() ?? [];
          final respondedIds = responders.map((d) => d['id']).toSet();
          final eligibleMatches = matches
              .where(
                (d) => d['eligible'] == true && !respondedIds.contains(d['id']),
              )
              .toList();
          final remaining = (r['units'] as num) - (r['received'] as num);
          return RefreshIndicator(
            onRefresh: reload,
            child: ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                RequestCard(r),
                if (active)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: OutlinedButton.icon(
                      onPressed: () => shareText(
                        requestShareText(r),
                        subject: '${r['blood_group']} blood needed',
                      ),
                      icon: const Icon(Icons.share_outlined),
                      label: const Text('Share on WhatsApp, Viber, Facebook…'),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (r['reason'] != null) Text('Reason: ${r['reason']}'),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Safe donor groups:',
                            style: TextStyle(color: Colors.grey.shade700),
                          ),
                          for (final g
                              in (r['compatible_groups'] as List)
                                  .cast<String>())
                            GroupBadge(g, size: 12),
                        ],
                      ),
                      if ((r['in_stock'] ?? 0) > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            '${r['in_stock']} safe unit(s) available at the blood bank.',
                            style: const TextStyle(
                              color: okGreen,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (!owner)
                  Card(
                    margin: const EdgeInsets.all(16),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Contact ${r['contact_name']}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            r['contact_phone'] ?? 'Their number is shown after you offer to donate.',
                            style: r['contact_phone'] == null
                                ? TextStyle(
                                    color: Colors.grey.shade700,
                                    fontSize: 13,
                                  )
                                : null,
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              if (r['contact_phone'] != null) ...[
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () =>
                                        callPhone(context, r['contact_phone']),
                                    icon: const Icon(Icons.call),
                                    label: const Text('Call'),
                                  ),
                                ),
                                const SizedBox(width: 10),
                              ],
                              if (active && r['can_respond'] == true)
                                Expanded(
                                  child: r['i_responded'] == true
                                      ? OutlinedButton(
                                          onPressed: () => act(
                                            () => s.delete(
                                              '/api/requests/${r['id']}/respond',
                                            ),
                                            'Your offer was withdrawn',
                                          ),
                                          child: const Text('Withdraw offer'),
                                        )
                                      : FilledButton.icon(
                                          onPressed: () => respond(r),
                                          icon: const Icon(
                                            Icons.volunteer_activism,
                                          ),
                                          label: const Text('I can donate'),
                                        ),
                                ),
                            ],
                          ),
                          if (active && r['can_respond'] != true)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                'Only donors with a safe blood group can offer. Set up your donor profile in Profile.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey.shade700,
                                ),
                              ),
                            ),
                          if (r['i_responded'] == true)
                            const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text(
                                'You offered to donate. The family can see your number.',
                                style: TextStyle(color: okGreen),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                if ((owner || s.isAdmin) && active)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (s.isAdmin && (r['in_stock'] ?? 0) > 0)
                          FilledButton.icon(
                            icon: const Icon(Icons.inventory_2_outlined),
                            label: Text('Give $remaining from stock'),
                            onPressed: () => act(() async {
                              final res = await s.post(
                                '/api/requests/${r['id']}/issue',
                              ) as Json;
                              if (res['short'] != null &&
                                  res['short'] > 0 &&
                                  mounted) {
                                showMsg(
                                  this.context,
                                  'Still ${res['short']} unit(s) short',
                                );
                              }
                            }, 'Units given from stock'),
                          ),
                        OutlinedButton(
                          onPressed: () async {
                            if (await confirmDialog(
                              context,
                              title: 'Mark as received?',
                              body: 'Do this when the patient has all the blood they need. The request will close.',
                              action: 'Mark received',
                            )) {
                              act(
                                () => s.patch(
                                  '/api/requests/${r['id']}/status',
                                  {'status': 'Fulfilled'},
                                ),
                                'Request closed. We hope the patient gets well soon.',
                              );
                            }
                          },
                          child: const Text('Got all blood'),
                        ),
                        TextButton(
                          onPressed: () async {
                            if (await confirmDialog(
                              context,
                              title: 'Cancel this request?',
                              body: 'Donors will no longer see it.',
                              action: 'Cancel request',
                              danger: true,
                            )) {
                              act(
                                () => s.patch(
                                  '/api/requests/${r['id']}/status',
                                  {'status': 'Cancelled'},
                                ),
                                'Request cancelled',
                              );
                            }
                          },
                          style: TextButton.styleFrom(
                            foregroundColor: brandRed,
                          ),
                          child: const Text('Cancel request'),
                        ),
                      ],
                    ),
                  ),
                if (owner || s.isAdmin) ...[
                  SectionTitle('Donors who offered (${responders.length})'),
                  if (responders.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        s.isAdmin
                            ? 'No one yet. Call the donors below. They are sorted by blood group and district.'
                            : 'No one yet. Ask the donors below. When they accept, their number shows here.',
                        style: TextStyle(color: Colors.grey.shade700),
                      ),
                    )
                  else
                    for (final d in responders)
                      DonorCard(
                        d,
                        message: d['message'],
                        trailing: s.isAdmin && active
                            ? _recordBtn(d, r['id'])
                            : null,
                      ),
                  if (active) ...[
                    SectionTitle('Matching donors (${eligibleMatches.length})'),
                    if (eligibleMatches.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          'No other eligible donors match right now.',
                          style: TextStyle(color: Colors.grey.shade700),
                        ),
                      )
                    else
                      for (final d in eligibleMatches)
                        s.isAdmin
                            ? DonorCard(d, trailing: _recordBtn(d, r['id']))
                            : AskDonorCard(
                                d,
                                requestId: r['id'] as int,
                                onChanged: refresh,
                              ),
                  ],
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _recordBtn(Json d, int requestId) => IconButton(
    tooltip: 'Record donation for this request',
    icon: const Icon(Icons.add_task),
    onPressed: () async {
      if (await recordDonation(context, d, requestId: requestId)) refresh();
    },
  );
}

// ===================== Donation asks =====================
class _AsksCard extends StatelessWidget {
  const _AsksCard(this.asks, {required this.onReturn});
  final Json? asks;
  final Future<void> Function() onReturn;
  @override
  Widget build(BuildContext context) {
    final incoming = (asks?['incoming_pending'] as num?)?.toInt() ?? 0;
    final accepted = (asks?['sent_accepted'] as num?)?.toInt() ?? 0;
    final waiting = (asks?['sent_pending'] as num?)?.toInt() ?? 0;
    if (incoming + accepted + waiting == 0) return const SizedBox.shrink();
    final urgent = incoming > 0;
    final text = [
      if (incoming > 0)
        '$incoming ${incoming == 1 ? 'person asked' : 'people asked'} you to donate',
      if (accepted > 0)
        '$accepted donor${accepted == 1 ? '' : 's'} accepted your ask',
      if (waiting > 0)
        '$waiting ask${waiting == 1 ? '' : 's'} waiting for a reply',
    ].join(' · ');
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      color: urgent ? brandRed.withValues(alpha: .07) : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: urgent ? brandRed : Colors.grey.shade300,
          width: urgent ? 1.5 : 1,
        ),
      ),
      child: ListTile(
        leading: Icon(Icons.forum_outlined, color: urgent ? brandRed : null),
        title: Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(
          urgent ? 'Tap to accept or decline' : 'Tap to see details',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => AsksScreen(startOnSent: !urgent)),
          );
          onReturn();
        },
      ),
    );
  }
}

class AsksScreen extends StatefulWidget {
  const AsksScreen({super.key, this.startOnSent = false});
  final bool startOnSent;
  @override
  State<AsksScreen> createState() => _AsksScreenState();
}

class _AsksScreenState extends State<AsksScreen> {
  int version = 0;
  void refresh() => setState(() => version++);

  Future<void> answer(Json a, bool accept) async {
    final s = Session.I;
    if (accept &&
        !await confirmDialog(
          context,
          title: 'Accept and share your number?',
          body:
              '${a['requester']['full_name']} will see your name and phone number and can call you. You will see their number too.',
          action: 'Accept',
          cancel: 'Not now',
        )) {
      return;
    }
    try {
      await s.post('/api/asks/${a['id']}/${accept ? 'accept' : 'decline'}');
      if (mounted) {
        showMsg(
          context,
          accept
              ? 'Thank you! Call them to plan the donation.'
              : 'Declined. They will not see your details.',
        );
      }
      refresh();
    } catch (e) {
      if (mounted) showMsg(context, e, error: true);
    }
  }

  Widget requestLine(Json? r) {
    if (r == null) return const SizedBox.shrink();
    final units = (r['units'] as num).toInt();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          GroupBadge(r['blood_group'], size: 12),
          Text(
            '$units unit${units == 1 ? '' : 's'} · ${r['hospital']}, ${r['district']}',
          ),
          UrgencyPill(r['urgency']),
          if (r['needed_by'] != null)
            Text(
              'by ${fmtDate(r['needed_by'])}',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
            ),
        ],
      ),
    );
  }

  Widget statusPill(String st) => switch (st) {
    'Accepted' => const Pill('Accepted', color: okGreen, filled: true),
    'Declined' => Pill('Declined', color: Colors.grey.shade700),
    _ => const Pill('Waiting', color: warnAmber),
  };

  Widget contactRow(
    BuildContext context,
    String name,
    String phone,
    String sms,
  ) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            phone,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        IconButton(
          tooltip: 'Send SMS',
          icon: const Icon(Icons.sms_outlined),
          onPressed: () => smsPhone(context, phone, sms),
        ),
        FilledButton.icon(
          onPressed: () => callPhone(context, phone),
          icon: const Icon(Icons.call, size: 18),
          label: const Text('Call'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      initialIndex: widget.startOnSent ? 1 : 0,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Donation asks'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Asked me'),
              Tab(text: 'I asked'),
            ],
          ),
        ),
        body: Loader<Json>(
          key: ValueKey(version),
          cacheKey: 'asks',
          load: () async => await Session.I.get('/api/asks') as Json,
          builder: (context, data, reload) {
            final incoming = (data['incoming'] as List).cast<Json>();
            final sent = (data['sent'] as List).cast<Json>();
            return TabBarView(
              children: [
                RefreshIndicator(
                  onRefresh: reload,
                  child: incoming.isEmpty
                      ? ListView(
                          children: [
                            EmptyState(
                              icon: Icons.forum_outlined,
                              title: 'No asks yet',
                              text: Session.I.myGroup == null
                                  ? 'Become a donor in Profile so people who need your blood group can ask you.'
                                  : 'When someone needs your blood group, their ask shows here. Your number stays private until you accept.',
                            ),
                          ],
                        )
                      : ListView(
                          padding: const EdgeInsets.only(bottom: 24),
                          children: [
                            for (final a in incoming)
                              Card(
                                margin: const EdgeInsets.fromLTRB(
                                  16,
                                  10,
                                  16,
                                  0,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              a['requester']['full_name'],
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 16,
                                              ),
                                            ),
                                          ),
                                          statusPill(a['status']),
                                        ],
                                      ),
                                      Text(
                                        'asked ${timeAgo(a['created_at'])}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.grey.shade700,
                                        ),
                                      ),
                                      requestLine(a['request'] as Json?),
                                      if (a['message'] != null)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 6,
                                          ),
                                          child: Text(
                                            '"${a['message']}"',
                                            style: const TextStyle(
                                              fontStyle: FontStyle.italic,
                                            ),
                                          ),
                                        ),
                                      if (a['status'] == 'Pending')
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 10,
                                          ),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: OutlinedButton(
                                                  onPressed: () =>
                                                      answer(a, false),
                                                  child: const Text('Decline'),
                                                ),
                                              ),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: FilledButton(
                                                  onPressed: () =>
                                                      answer(a, true),
                                                  child: const Text('Accept'),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      if (a['status'] == 'Accepted' &&
                                          a['requester']['phone'] != null)
                                        contactRow(
                                          context,
                                          a['requester']['full_name'],
                                          a['requester']['phone'],
                                          'Namaste, I accepted your blood donation ask on the Blood Bank app. When and where should I come?',
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                ),
                RefreshIndicator(
                  onRefresh: reload,
                  child: sent.isEmpty
                      ? ListView(
                          children: const [
                            EmptyState(
                              icon: Icons.send_outlined,
                              title: 'You have not asked anyone',
                              text: 'In Find donors, tap Ask on a donor. Their number shows here when they accept.',
                            ),
                          ],
                        )
                      : ListView(
                          padding: const EdgeInsets.only(bottom: 24),
                          children: [
                            for (final a in sent)
                              Card(
                                margin: const EdgeInsets.fromLTRB(
                                  16,
                                  10,
                                  16,
                                  0,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          GroupBadge(a['donor']['blood_group']),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              a['donor']['full_name'],
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 16,
                                              ),
                                            ),
                                          ),
                                          statusPill(a['status']),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '${a['donor']['district']} · asked ${timeAgo(a['created_at'])}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.grey.shade700,
                                        ),
                                      ),
                                      requestLine(a['request'] as Json?),
                                      if (a['status'] == 'Accepted' &&
                                          a['donor']['phone'] != null)
                                        contactRow(
                                          context,
                                          a['donor']['full_name'],
                                          a['donor']['phone'],
                                          'Namaste ${a['donor']['full_name']}, thank you for accepting on the Blood Bank app. Can we talk about the donation?',
                                        ),
                                      if (a['status'] == 'Declined')
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 6,
                                          ),
                                          child: Text(
                                            'This donor is not available. Please ask other donors.',
                                            style: TextStyle(
                                              color: Colors.grey.shade700,
                                            ),
                                          ),
                                        ),
                                      if (a['status'] == 'Pending')
                                        Align(
                                          alignment: Alignment.centerRight,
                                          child: TextButton(
                                            onPressed: () async {
                                              try {
                                                await Session.I.delete(
                                                  '/api/asks/${a['id']}',
                                                );
                                                refresh();
                                              } catch (e) {
                                                if (context.mounted) {
                                                  showMsg(
                                                    context,
                                                    e,
                                                    error: true,
                                                  );
                                                }
                                              }
                                            },
                                            child: const Text('Cancel ask'),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

// ===================== Profile =====================
class ProfileTab extends StatelessWidget {
  const ProfileTab({super.key});

  @override
  Widget build(BuildContext context) {
    final s = Session.I;
    return Loader<Json>(
      cacheKey: 'profile',
      load: () async => await s.get('/api/me') as Json,
      builder: (context, me, reload) {
        final u = me['user'] as Json;
        final donor = me['donor'] as Json?;
        s.myGroup = donor?['blood_group'] as String?;
        s.user = u; // fresh google / password flags
        final history = (me['history'] as List).cast<Json>();
        Future<void> editDonor() async {
          final ok = await Navigator.push<bool>(
            context,
            MaterialPageRoute(builder: (_) => DonorFormScreen(initial: donor)),
          );
          if (ok == true && context.mounted) {
            showMsg(
              context,
              donor == null
                  ? 'Thank you for registering as a donor!'
                  : 'Profile saved',
            );
            reload();
          }
        }

        return RefreshIndicator(
          onRefresh: reload,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              ListTile(
                contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                leading: CircleAvatar(
                  backgroundColor: brandRed,
                  foregroundColor: Colors.white,
                  child: Text(
                    u['full_name'].toString().isNotEmpty
                        ? u['full_name'][0].toUpperCase()
                        : '?',
                  ),
                ),
                title: Text(
                  u['full_name'],
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                  ),
                ),
                subtitle: Text(
                  '${u['phone']}${u['role'] == 'admin' ? ' · Blood bank staff' : ''}',
                ),
              ),
              if (donor == null)
                Card(
                  margin: const EdgeInsets.all(16),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Icon(
                          Icons.volunteer_activism_outlined,
                          color: brandRed,
                          size: 32,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'One donation can save up to 3 lives',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Register as a donor so people nearby who need your blood group can find you.',
                          style: TextStyle(color: Colors.grey.shade700),
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: editDonor,
                          child: const Text('Become a donor'),
                        ),
                      ],
                    ),
                  ),
                )
              else ...[
                Card(
                  margin: const EdgeInsets.all(16),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            GroupBadge(donor['blood_group'], size: 20),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: EligibilityPill(donor),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        _kv(
                          'Age',
                          '${donor['age']} years · ${donor['gender']}',
                        ),
                        _kv('Weight', '${donor['weight_kg']} kg'),
                        _kv(
                          'Location',
                          [
                            donor['district'],
                            donor['address'],
                          ].where((e) => e != null).join(', '),
                        ),
                        _kv(
                          'Last donation',
                          donor['last_donation'] == null
                              ? 'Never'
                              : fmtDate(donor['last_donation']),
                        ),
                        if (donor['next_eligible'] != null)
                          _kv(
                            'Can donate from',
                            fmtDate(donor['next_eligible']),
                          ),
                        if (donor['emergency_contact'] != null)
                          _kv('Emergency contact', donor['emergency_contact']),
                        if (donor['medical_notes'] != null)
                          _kv('Health notes', donor['medical_notes']),
                        const Divider(height: 24),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Available to donate'),
                          subtitle: const Text(
                            'Others can find you when this is on',
                          ),
                          value: donor['available'] == true,
                          onChanged: (v) async {
                            try {
                              await s.patch('/api/me/donor/availability', {
                                'available': v,
                              });
                              reload();
                            } catch (e) {
                              if (context.mounted) {
                                showMsg(context, e, error: true);
                              }
                            }
                          },
                        ),
                        OutlinedButton.icon(
                          onPressed: editDonor,
                          icon: const Icon(Icons.edit_outlined),
                          label: const Text('Edit donor profile'),
                        ),
                      ],
                    ),
                  ),
                ),
                if (history.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 16),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: brandRed.withValues(alpha: .06),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.favorite, color: brandRed),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'You have donated ${history.length} time${history.length == 1 ? '' : 's'}. '
                            'That can help up to ${history.length * 3} patients. Thank you!',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                SectionTitle('My donations (${history.length})'),
                if (history.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      'Donations recorded by the blood bank will show here.',
                      style: TextStyle(color: Colors.grey.shade700),
                    ),
                  )
                else
                  for (final h in history)
                    ListTile(
                      leading: const Icon(Icons.water_drop, color: brandRed),
                      title: Text(fmtDate(h['donated_on'])),
                      subtitle: Text(
                        [
                          if (h['location'] != null) h['location'],
                          if (h['hemoglobin'] != null)
                            'Hb ${h['hemoglobin']} g/dL',
                          if (h['request_id'] != null) 'For a patient request',
                        ].join(' · '),
                      ),
                    ),
              ],
              const Divider(height: 32),
              ListTile(
                leading: const Icon(Icons.lock_outline),
                title: Text(
                  Session.I.user?['has_password'] == false
                      ? 'Set a password'
                      : 'Change password',
                ),
                subtitle: Session.I.user?['has_password'] == false
                    ? const Text('So you can also log in with your phone')
                    : null,
                onTap: () => _changePassword(context),
              ),
              _GoogleTile(onChanged: reload),
              ListTile(
                leading: const Icon(Icons.forum_outlined),
                title: const Text('Donation asks'),
                subtitle: const Text('Asks you received and sent'),
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const AsksScreen()),
                  );
                  reload();
                },
              ),
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('Who can donate?'),
                onTap: () => showDonorRules(context),
              ),
              ListTile(
                leading: const Icon(Icons.shield_outlined),
                title: const Text('Your privacy'),
                onTap: () => showPrivacy(context),
              ),
              ListTile(
                leading: const Icon(Icons.share_outlined),
                title: const Text('Invite friends to donate'),
                subtitle: const Text('Share the app download link'),
                onTap: () => shareText(
                  'Join me on the free Blood Bank app. Register as a donor or find blood fast: $siteUrl',
                  subject: 'Blood Bank app',
                ),
              ),
              const AppUpdateCard(),
              ListTile(
                leading: const Icon(Icons.logout, color: brandRed),
                title: const Text('Log out', style: TextStyle(color: brandRed)),
                onTap: () async {
                  if (await confirmDialog(
                    context,
                    title: 'Log out?',
                    body: 'You will need your phone and password to log in again.',
                    action: 'Log out',
                  )) {
                    s.logout();
                  }
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.person_remove_outlined,
                  color: Colors.grey.shade700,
                ),
                title: Text(
                  'Delete my account',
                  style: TextStyle(color: Colors.grey.shade800),
                ),
                onTap: () async {
                  if (!await confirmDialog(
                    context,
                    title: 'Delete your account?',
                    body: 'Your login and donor profile will be removed for good. Blood requests you posted stay so families can still be helped. This cannot be undone.',
                    action: 'Delete account',
                    danger: true,
                  )) {
                    return;
                  }
                  try {
                    await s.delete('/api/me');
                    await s.logout();
                  } catch (e) {
                    if (context.mounted) showMsg(context, e, error: true);
                  }
                },
              ),
              Center(
                child: Text(
                  'Version $appVersion · ${Uri.parse(apiUrl).host}',
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _kv(String k, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 130,
          child: Text(k, style: TextStyle(color: Colors.grey.shade700)),
        ),
        Expanded(child: Text(v)),
      ],
    ),
  );


  Future<void> _changePassword(BuildContext context) async {
    final cur = TextEditingController(), next = TextEditingController();
    final first = Session.I.user?['has_password'] == false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(first ? 'Set a password' : 'Change password'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!first) ...[
              TextField(
                controller: cur,
                obscureText: true,
                decoration: field('Current password'),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: next,
              obscureText: true,
              decoration: field('New password', hint: 'At least 6 characters'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(first ? 'Save password' : 'Change password'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Session.I.post('/api/auth/password', {
        'current_password': cur.text,
        'new_password': next.text,
      });
      if (first) {
        await Session.I.setUser({...?Session.I.user, 'has_password': true});
      }
      if (context.mounted) {
        showMsg(context, first ? 'Password saved' : 'Password changed');
      }
    } catch (e) {
      if (context.mounted) showMsg(context, e, error: true);
    }
  }
}

class _GoogleTile extends StatelessWidget {
  const _GoogleTile({required this.onChanged});
  final VoidCallback onChanged;

  Future<void> _connect(BuildContext context) async {
    try {
      final token = await googleIdToken();
      if (token == null) return;
      final res = await Session.I.post('/api/me/google', {'id_token': token});
      await Session.I.setUser((res as Json)['user'] as Json);
      onChanged();
      if (context.mounted) showMsg(context, 'Google account connected');
    } catch (e) {
      if (context.mounted) showMsg(context, e, error: true);
    }
  }

  Future<void> _disconnect(BuildContext context) async {
    if (!await confirmDialog(
      context,
      title: 'Disconnect Google?',
      body: 'You will log in with your phone number and password only.',
      action: 'Disconnect',
    )) {
      return;
    }
    try {
      final res = await Session.I.delete('/api/me/google');
      await Session.I.setUser((res as Json)['user'] as Json);
      onChanged();
    } catch (e) {
      if (context.mounted) showMsg(context, e, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = Session.I.user ?? const {};
    final on = u['google'] == true;
    return ListTile(
      leading: const Text(
        'G',
        style: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w800,
          color: Color(0xFF4285F4),
        ),
      ),
      title: Text(on ? 'Google connected' : 'Connect Google'),
      subtitle: Text(
        on
            ? (u['email'] as String? ?? 'Log in with Google')
            : 'Log in with your Google account next time',
      ),
      trailing: on && u['has_password'] == true
          ? TextButton(
              onPressed: () => _disconnect(context),
              child: const Text('Disconnect'),
            )
          : null,
      onTap: on ? null : () => _connect(context),
    );
  }
}

// ===================== Staff: stock & donors =====================
class AdminTab extends StatefulWidget {
  const AdminTab({super.key});
  @override
  State<AdminTab> createState() => _AdminTabState();
}

class _AdminTabState extends State<AdminTab> {
  String view = 'stock';
  int version = 0;
  final search = TextEditingController();
  String? group;

  void refresh() => setState(() => version++);

  @override
  Widget build(BuildContext context) {
    final s = Session.I;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          if (view == 'stock') {
            if (await _addStock(context)) refresh();
          } else {
            final ok = await Navigator.push<bool>(
              context,
              MaterialPageRoute(
                builder: (_) => const DonorFormScreen(mode: 'new'),
              ),
            );
            if (ok == true) refresh();
          }
        },
        icon: const Icon(Icons.add),
        label: Text(view == 'stock' ? 'Add units' : 'Add donor'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Blood bank',
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                if (view == 'donors')
                  IconButton(
                    tooltip: 'Export donor list (CSV)',
                    icon: const Icon(Icons.file_download_outlined),
                    onPressed: () => _export(context),
                  ),
                IconButton(
                  tooltip: 'Manage an account (reset password, staff)',
                  icon: const Icon(Icons.manage_accounts_outlined),
                  onPressed: () => _manageAccount(context),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'stock', label: Text('Stock')),
                ButtonSegment(value: 'donors', label: Text('All donors')),
              ],
              selected: {view},
              onSelectionChanged: (x) => setState(() => view = x.first),
            ),
          ),
          if (view == 'donors')
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: search,
                      decoration: field(
                        'Search name or phone',
                        suffix: IconButton(
                          icon: const Icon(Icons.search),
                          tooltip: 'Search',
                          onPressed: refresh,
                        ),
                      ),
                      onSubmitted: (_) => refresh(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  DropdownButton<String?>(
                    value: group,
                    hint: const Text('Group'),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('All')),
                      for (final g in s.groups)
                        DropdownMenuItem(value: g, child: Text(g)),
                    ],
                    onChanged: (v) {
                      group = v;
                      refresh();
                    },
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Expanded(
            child: view == 'stock'
                ? Loader<Json>(
                    key: ValueKey('stock$version'),
                    cacheKey: 'stock',
                    load: () async => await s.get('/api/stock') as Json,
                    builder: (context, data, reload) {
                      final lots = (data['lots'] as List? ?? []).cast<Json>();
                      final soon = isoDate(
                        DateTime.now().add(const Duration(days: 7)),
                      );
                      return RefreshIndicator(
                        onRefresh: reload,
                        child: ListView(
                          padding: const EdgeInsets.only(bottom: 90),
                          children: [
                            const SizedBox(height: 8),
                            StockGrid(data['summary'] as List),
                            const SectionTitle('Lots (first to expire on top)'),
                            if (lots.isEmpty)
                              const EmptyState(
                                icon: Icons.inventory_2_outlined,
                                title: 'Stock is empty',
                                text: 'Record a donation or add units.',
                              ),
                            for (final l in lots)
                              ListTile(
                                leading: GroupBadge(l['blood_group']),
                                title: Text(
                                  '${l['units']} unit${l['units'] == 1 ? '' : 's'} · expires ${fmtDate(l['expires_on'])}',
                                ),
                                subtitle: Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        l['source'] ?? '',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (l['expired'] == true) ...[
                                      const SizedBox(width: 6),
                                      const Pill(
                                        'Expired',
                                        color: brandRed,
                                        filled: true,
                                      ),
                                    ] else if ((l['expires_on'] as String)
                                            .compareTo(soon) <=
                                        0) ...[
                                      const SizedBox(width: 6),
                                      const Pill('Soon', color: warnAmber),
                                    ],
                                  ],
                                ),
                                trailing: IconButton(
                                  tooltip: 'Discard lot',
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () async {
                                    if (await confirmDialog(
                                      context,
                                      title: 'Discard this lot?',
                                      body:
                                          'Use this for expired or damaged blood. ${l['units']} unit(s) of ${l['blood_group']} will be removed from stock.',
                                      action: 'Discard',
                                      danger: true,
                                    )) {
                                      try {
                                        await s.delete('/api/stock/${l['id']}');
                                        reload();
                                      } catch (e) {
                                        if (context.mounted) {
                                          showMsg(context, e, error: true);
                                        }
                                      }
                                    }
                                  },
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  )
                : Loader<List>(
                    key: ValueKey('donors$version'),
                    load: () async => await s.get('/api/donors', {
                      'search': search.text.trim(),
                      'group': group ?? '',
                    }) as List,
                    builder: (context, data, reload) {
                      final list = data.cast<Json>();
                      if (list.isEmpty) {
                        return const EmptyState(
                          icon: Icons.people_outline,
                          title: 'No donors found',
                          text: 'Change the search, or add a donor.',
                        );
                      }
                      return RefreshIndicator(
                        onRefresh: reload,
                        child: ListView.separated(
                          padding: const EdgeInsets.only(bottom: 90),
                          itemCount: list.length + 1,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, i) {
                            if (i == 0) {
                              return Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  4,
                                  16,
                                  8,
                                ),
                                child: Text(
                                  '${list.length} donor${list.length == 1 ? '' : 's'} · ${list.where((d) => d['eligible'] == true).length} can give today',
                                  style: TextStyle(color: Colors.grey.shade700),
                                ),
                              );
                            }
                            final d = list[i - 1];
                            return ListTile(
                              leading: GroupBadge(d['blood_group']),
                              title: Text(d['full_name']),
                              subtitle: Text(
                                '${d['phone']} · ${d['district']}${d['available'] == true ? '' : ' · unavailable'}',
                              ),
                              trailing: EligibilityPill(d),
                              onTap: () => _donorActions(context, d),
                            );
                          },
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _donorActions(BuildContext context, Json d) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                d['full_name'],
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text('${d['blood_group']} · ${d['phone']}'),
            ),
            ListTile(
              leading: const Icon(Icons.call),
              title: const Text('Call'),
              onTap: () => Navigator.pop(c, 'call'),
            ),
            ListTile(
              leading: const Icon(Icons.add_task),
              title: const Text('Record donation (to stock)'),
              onTap: () => Navigator.pop(c, 'donate'),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Edit details'),
              onTap: () => Navigator.pop(c, 'edit'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: brandRed),
              title: const Text(
                'Delete donor',
                style: TextStyle(color: brandRed),
              ),
              onTap: () => Navigator.pop(c, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    switch (action) {
      case 'call':
        callPhone(context, d['phone']);
      case 'donate':
        if (await recordDonation(context, d)) refresh();
      case 'edit':
        final ok = await Navigator.push<bool>(
          context,
          MaterialPageRoute(
            builder: (_) => DonorFormScreen(mode: 'edit', initial: d),
          ),
        );
        if (ok == true) refresh();
      case 'delete':
        if (await confirmDialog(
          context,
          title: 'Delete ${d['full_name']}?',
          body: 'Their donor record and donation history will be removed. This cannot be undone.',
          action: 'Delete donor',
          danger: true,
        )) {
          try {
            await Session.I.delete('/api/donors/${d['id']}');
            refresh();
          } catch (e) {
            if (context.mounted) showMsg(context, e, error: true);
          }
        }
    }
  }

  /// Donor list as a CSV file (opens in Excel / Google Sheets), shared with the phone's share menu.
  Future<void> _export(BuildContext context) async {
    try {
      final list = (await Session.I.get('/api/donors', {
        'search': search.text.trim(),
        'group': group ?? '',
      }) as List).cast<Json>();
      String cell(Object? v) {
        final t = (v ?? '').toString();
        return RegExp(r'[",\n\r]').hasMatch(t)
            ? '"${t.replaceAll('"', '""')}"'
            : t;
      }

      const cols = [
        'full_name',
        'phone',
        'blood_group',
        'gender',
        'age',
        'weight_kg',
        'district',
        'address',
        'email',
        'last_donation',
        'eligible',
        'next_eligible',
        'available',
        'emergency_contact',
        'medical_notes',
        'created_at',
      ];
      const heads = [
        'Name',
        'Phone',
        'Blood group',
        'Gender',
        'Age',
        'Weight (kg)',
        'District',
        'Area',
        'Email',
        'Last donation',
        'Can donate now',
        'Can donate from',
        'Available',
        'Emergency contact',
        'Health notes',
        'Registered',
      ];
      final csv = StringBuffer('\uFEFF${heads.join(',')}\r\n');
      for (final d in list) {
        csv.write(
          '${cols.map((c) => cell(switch (c) {
            'eligible' || 'available' => d[c] == true ? 'Yes' : 'No',
            'created_at' => (d[c] ?? '').toString().split('T').first,
            _ => d[c],
          })).join(',')}\r\n',
        );
      }
      final name = 'donors-${isoDate(DateTime.now())}.csv';
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              utf8.encode(csv.toString()),
              mimeType: 'text/csv',
              name: name,
            ),
          ],
          fileNameOverrides: [name],
          subject: 'Blood Bank donor list',
        ),
      );
    } catch (e) {
      if (context.mounted) showMsg(context, e, error: true);
    }
  }

  Future<void> _manageAccount(BuildContext context) async {
    final phone = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Manage an account'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Reset a forgotten password, or give someone staff access.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: phone,
              autofocus: true,
              keyboardType: TextInputType.phone,
              decoration: field('Their phone number', hint: '98XXXXXXXX'),
              onSubmitted: (_) => Navigator.pop(c, true),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Find account'),
          ),
        ],
      ),
    );
    if (go != true || phone.text.trim().isEmpty || !context.mounted) return;
    final s = Session.I;
    Json u;
    try {
      u = await s.get('/api/users', {'phone': phone.text.trim()}) as Json;
    } catch (e) {
      if (context.mounted) showMsg(context, e, error: true);
      return;
    }
    if (!context.mounted) return;
    final isStaff = u['role'] == 'admin', isMe = u['id'] == s.user?['id'];
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: CircleAvatar(
                backgroundColor: brandRed,
                foregroundColor: Colors.white,
                child: Text(
                  u['blood_group'] ?? '–',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              title: Text(
                u['full_name'],
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                '${u['phone']} · ${isStaff
                    ? 'Staff'
                    : u['donor_id'] != null
                    ? 'Donor'
                    : 'User'} · joined ${fmtDate(u['created_at'])}',
              ),
            ),
            ListTile(
              leading: const Icon(Icons.key_outlined),
              title: const Text('Reset password'),
              subtitle: const Text('Gives a temporary password'),
              onTap: () => Navigator.pop(c, 'reset'),
            ),
            if (!isStaff)
              ListTile(
                leading: const Icon(Icons.admin_panel_settings_outlined),
                title: const Text('Make staff'),
                subtitle: const Text(
                  'They get the Bank tab and full donor list',
                ),
                onTap: () => Navigator.pop(c, 'admin'),
              ),
            if (isStaff && !isMe)
              ListTile(
                leading: const Icon(
                  Icons.remove_moderator_outlined,
                  color: brandRed,
                ),
                title: const Text(
                  'Remove staff access',
                  style: TextStyle(color: brandRed),
                ),
                onTap: () => Navigator.pop(c, 'user'),
              ),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    try {
      if (action == 'reset') {
        if (!await confirmDialog(
          context,
          title: 'Reset password for ${u['full_name']}?',
          body: 'Their old password will stop working.',
          action: 'Reset',
        )) {
          return;
        }
        final r = await s.post('/api/users/${u['id']}/reset-password') as Json;
        if (!context.mounted) return;
        final pw = r['temp_password'] as String;
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Temporary password'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Give this to ${u['full_name']}. They should change it in Profile → Change password.',
                ),
                const SizedBox(height: 16),
                Center(
                  child: SelectableText(
                    pw,
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 2,
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => smsPhone(
                  c,
                  u['phone'],
                  'Your Blood Bank app temporary password is $pw . Log in and change it in Profile.',
                ),
                child: const Text('Send by SMS'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Done'),
              ),
            ],
          ),
        );
      } else {
        final makeStaff = action == 'admin';
        if (!await confirmDialog(
          context,
          title: makeStaff
              ? 'Make ${u['full_name']} staff?'
              : 'Remove staff access?',
          body: makeStaff
              ? 'They will see every donor\'s details and can manage stock and accounts.'
              : '${u['full_name']} will become a normal user.',
          action: makeStaff ? 'Make staff' : 'Remove access',
          danger: !makeStaff,
        )) {
          return;
        }
        await s.patch('/api/users/${u['id']}/role', {'role': action});
        if (context.mounted) {
          showMsg(
            context,
            makeStaff
                ? '${u['full_name']} is now staff. They should log out and in again.'
                : 'Staff access removed',
          );
        }
      }
    } catch (e) {
      if (context.mounted) showMsg(context, e, error: true);
    }
  }

  Future<bool> _addStock(BuildContext context) async {
    String? g;
    int units = 1;
    final source = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Add units to stock'),
          content: SizedBox(
            width: 320,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GroupPicker(value: g, onChanged: (x) => set(() => g = x)),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Text('Units'),
                      const Spacer(),
                      IconButton(
                        onPressed: units > 1 ? () => set(() => units--) : null,
                        icon: const Icon(Icons.remove),
                        tooltip: 'Fewer',
                      ),
                      Text(
                        '$units',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      IconButton(
                        onPressed: () => set(() => units++),
                        icon: const Icon(Icons.add),
                        tooltip: 'More',
                      ),
                    ],
                  ),
                  TextField(
                    controller: source,
                    decoration: field('Source', hint: 'Camp, transfer…'),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Expires 35 days from today.',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: g == null ? null : () => Navigator.pop(c, true),
              child: const Text('Add to stock'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return false;
    try {
      await Session.I.post('/api/stock', {
        'blood_group': g,
        'units': units,
        'source': source.text.trim(),
      });
      if (context.mounted) showMsg(context, '$units unit(s) of $g added');
      return true;
    } catch (e) {
      if (context.mounted) showMsg(context, e, error: true);
      return false;
    }
  }
}

// ---------- Shared sheets ----------
void showDonorRules(BuildContext context) => showModalBottomSheet(
  context: context,
  showDragHandle: true,
  builder: (c) => const Padding(
    padding: EdgeInsets.fromLTRB(20, 0, 20, 28),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Who can donate blood?',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        SizedBox(height: 12),
        Text(
          '• Age 18 to 65 years\n• Weight 45 kg or more\n• 3 months since your last donation (4 months for women)\n• Feeling healthy today, no fever or cold\n'
          '• Hemoglobin 12.5 g/dL or more (checked at the bank)\n• No tattoo, piercing or major surgery in the last 6 months\n• Not pregnant or breastfeeding\n\n'
          'Eat a meal and drink water before donating. The blood bank will do a short health check first.',
        ),
        SizedBox(height: 12),
        Text(
          'Blood compatibility',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        SizedBox(height: 4),
        Text(
          'O- can give to everyone. AB+ can receive from everyone. The app only shows donors whose blood is safe for the patient.',
        ),
      ],
    ),
  ),
);

void showPrivacy(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => const SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'How we protect you',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(height: 12),
            Text(
              '• Other people see only your first name and last initial, blood group, district and whether you can donate now.\n'
              '• Your phone number, age and address are shared only with someone whose ask you accept, or a family you offer to help.\n'
              '• Your weight and health notes are never shown to other users.\n'
              '• A family\'s phone number and the patient\'s full name are shown only to donors who offer to help.\n'
              '• If you decline an ask, that person cannot ask you again for 3 days.\n'
              '• Turn off "Available to donate" to hide from search, or delete your account anytime.\n'
              '• Blood bank staff can see full donor details to manage donations safely.',
            ),
          ],
        ),
      ),
    ),
  );

