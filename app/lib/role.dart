import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'forms.dart';
import 'widgets.dart';

const modeTitles = {
  'patient': 'I need blood',
  'donor': 'I want to donate',
  'both': 'Both',
};
const modeTexts = {
  'patient': 'Post a request for a patient. We alert matching donors near you straight away.',
  'donor': 'Get an alert when someone near you needs your blood group, and offer to help.',
  'both': 'Request blood when your family needs it, and donate when you can.',
};
const modeIcons = {
  'patient': Icons.local_hospital_outlined,
  'donor': Icons.volunteer_activism_outlined,
  'both': Icons.sync_alt,
};

/// Asked once after sign-in, and from Profile to change it.
class RoleScreen extends StatefulWidget {
  const RoleScreen({super.key, this.changing = false});
  final bool changing;
  @override
  State<RoleScreen> createState() => _RoleScreenState();
}

class _RoleScreenState extends State<RoleScreen> {
  late String? picked = Session.I.mode;
  bool saving = false;
  String? error;

  Future<void> save() async {
    final m = picked;
    if (m == null) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final needsDonor = m != 'patient' && Session.I.myGroup == null;
      // set up the donor profile before switching, so Home is ready
      if (needsDonor && mounted) {
        await Navigator.push<bool>(
          context,
          MaterialPageRoute(builder: (_) => const DonorFormScreen()),
        );
      }
      await Session.I.setMode(m);
      if (widget.changing && mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final name = (Session.I.user?['full_name'] ?? '')
        .toString()
        .split(' ')
        .first;
    return Scaffold(
      appBar: widget.changing
          ? AppBar(title: const Text('How I use the app'))
          : null,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
              children: [
                if (!widget.changing) ...[
                  const Icon(Icons.water_drop, color: brandRed, size: 40),
                  const SizedBox(height: 12),
                  Text(
                    name.isEmpty ? 'Welcome' : 'Welcome, $name',
                    textAlign: TextAlign.center,
                    style: t.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
                Text(
                  'How will you use Blood Bank?',
                  textAlign: TextAlign.center,
                  style: t.titleMedium?.copyWith(
                    color: Colors.grey.shade800,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 20),
                for (final m in const ['patient', 'donor', 'both'])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _ModeCard(
                      mode: m,
                      selected: picked == m,
                      onTap: saving ? null : () => setState(() => picked = m),
                    ),
                  ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      error!,
                      style: const TextStyle(color: brandRed),
                    ),
                  ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: picked == null || saving ? null : save,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Continue', style: TextStyle(fontSize: 16)),
                ),
                const SizedBox(height: 12),
                Text(
                  'You can change this any time in Profile.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({required this.mode, required this.selected, this.onTap});
  final String mode;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? brandRed.withValues(alpha: .06) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected ? brandRed : const Color(0xFFE6E0DB),
          width: selected ? 1.8 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: selected ? brandRed : brandRed.withValues(alpha: .08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  modeIcons[mode],
                  color: selected ? Colors.white : brandRed,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      modeTitles[mode]!,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      modeTexts[mode]!,
                      style: TextStyle(
                        color: Colors.grey.shade700,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_off,
                color: selected ? brandRed : Colors.grey.shade400,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
