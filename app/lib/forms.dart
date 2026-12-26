import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'widgets.dart';

/// All 77 districts of Nepal.
const districts = [
  'Achham',
  'Arghakhanchi',
  'Baglung',
  'Baitadi',
  'Bajhang',
  'Bajura',
  'Banke',
  'Bara',
  'Bardiya',
  'Bhaktapur',
  'Bhojpur',
  'Chitwan',
  'Dadeldhura',
  'Dailekh',
  'Dang',
  'Darchula',
  'Dhading',
  'Dhankuta',
  'Dhanusha',
  'Dolakha',
  'Dolpa',
  'Doti',
  'Gorkha',
  'Gulmi',
  'Humla',
  'Ilam',
  'Jajarkot',
  'Jhapa',
  'Jumla',
  'Kailali',
  'Kalikot',
  'Kanchanpur',
  'Kapilvastu',
  'Kaski',
  'Kathmandu',
  'Kavrepalanchok',
  'Khotang',
  'Lalitpur',
  'Lamjung',
  'Mahottari',
  'Makwanpur',
  'Manang',
  'Morang',
  'Mugu',
  'Mustang',
  'Myagdi',
  'Nawalpur',
  'Nuwakot',
  'Okhaldhunga',
  'Palpa',
  'Panchthar',
  'Parasi',
  'Parbat',
  'Parsa',
  'Pyuthan',
  'Ramechhap',
  'Rasuwa',
  'Rautahat',
  'Rolpa',
  'Rukum East',
  'Rukum West',
  'Rupandehi',
  'Salyan',
  'Sankhuwasabha',
  'Saptari',
  'Sarlahi',
  'Sindhuli',
  'Sindhupalchok',
  'Siraha',
  'Solukhumbu',
  'Sunsari',
  'Surkhet',
  'Syangja',
  'Tanahun',
  'Taplejung',
  'Terhathum',
  'Udayapur',
];

InputDecoration field(String label, {String? hint, Widget? suffix}) =>
    InputDecoration(
      labelText: label,
      hintText: hint,
      suffixIcon: suffix,
      border: const OutlineInputBorder(),
    );

/// Districts starting with the text first, then ones containing it.
Iterable<String> matchDistricts(String text) {
  final t = text.trim().toLowerCase();
  if (t.isEmpty) return const [];
  return [
    ...districts.where((d) => d.toLowerCase().startsWith(t)),
    ...districts.where(
      (d) => !d.toLowerCase().startsWith(t) && d.toLowerCase().contains(t),
    ),
  ];
}

String? requiredField(String? v) =>
    (v == null || v.trim().isEmpty) ? 'Required' : null;
String? phoneCheck(String? v) {
  if (v == null || v.trim().isEmpty) return 'Required';
  return RegExp(r'^\+?[0-9][0-9\s-]{6,16}$').hasMatch(v.trim())
      ? null
      : 'Use digits, e.g. 98XXXXXXXX';
}

/// Date field that opens a calendar.
class DateField extends StatelessWidget {
  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.first,
    this.last,
    this.validator,
    this.clearable = true,
  });
  final String label;
  final String? value;
  final ValueChanged<String?> onChanged;
  final DateTime? first, last;
  final FormFieldValidator<String>? validator;
  final bool clearable;
  @override
  Widget build(BuildContext context) => FormField<String>(
    initialValue: value,
    validator: validator,
    builder: (state) => InkWell(
      onTap: () async {
        final now = DateTime.now();
        final init =
            DateTime.tryParse(value ?? '') ??
            (last != null && last!.isBefore(now) ? last! : now);
        final d = await showDatePicker(
          context: context,
          initialDate: init,
          firstDate: first ?? DateTime(1940),
          lastDate: last ?? DateTime(now.year + 2),
        );
        if (d != null) {
          state.didChange(isoDate(d));
          onChanged(isoDate(d));
        }
      },
      child: InputDecorator(
        decoration: field(
          label,
          suffix: value != null && clearable
              ? IconButton(
                  icon: const Icon(Icons.clear),
                  tooltip: 'Clear',
                  onPressed: () {
                    state.didChange(null);
                    onChanged(null);
                  },
                )
              : const Icon(Icons.calendar_today_outlined),
        ).copyWith(errorText: state.errorText),
        child: Text(
          value == null ? 'Choose date' : fmtDate(value),
          style: TextStyle(color: value == null ? Colors.grey.shade600 : null),
        ),
      ),
    ),
  );
}

/// Donor profile form. mode: 'me' (own profile), 'new' / 'edit' (staff).
class DonorFormScreen extends StatefulWidget {
  const DonorFormScreen({super.key, this.initial, this.mode = 'me'});
  final Json? initial;
  final String mode;
  @override
  State<DonorFormScreen> createState() => _DonorFormScreenState();
}

class _DonorFormScreenState extends State<DonorFormScreen> {
  final _form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> c;
  String? group, gender, dob, lastDonation;
  bool available = true, consent = false, saving = false;
  String? error;

  bool get isNew => widget.initial == null;

  @override
  void initState() {
    super.initState();
    final i = widget.initial ?? {};
    final u = Session.I.user ?? {};
    final mine = widget.mode == 'me';
    String init(String k) =>
        (i[k] ??
                (mine && isNew && (k == 'full_name' || k == 'phone')
                    ? u[k]
                    : null) ??
                '')
            .toString();
    c = {
      for (final k in [
        'full_name',
        'phone',
        'email',
        'weight_kg',
        'district',
        'address',
        'medical_notes',
        'emergency_contact',
      ])
        k: TextEditingController(text: init(k)),
    };
    group = i['blood_group'];
    gender = i['gender'];
    dob = i['dob'];
    lastDonation = i['last_donation'];
    available = i['available'] ?? true;
    consent = !isNew || widget.mode != 'me';
  }

  @override
  void dispose() {
    for (final x in c.values) {
      x.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    setState(() => error = null);
    if (!_form.currentState!.validate()) return;
    if (widget.mode == 'me' && isNew && !consent) {
      setState(
        () => error =
            'Please tick the box so people who need blood can contact you.',
      );
      return;
    }
    setState(() => saving = true);
    final body = {
      for (final e in c.entries) e.key: e.value.text.trim(),
      'blood_group': group,
      'gender': gender,
      'dob': dob,
      'last_donation': lastDonation,
      'available': available,
      'consent': consent,
    };
    try {
      final s = Session.I;
      if (widget.mode == 'me') {
        await s.put('/api/me/donor', body);
        s.myGroup = group;
      } else if (isNew) {
        await s.post('/api/donors', body);
      } else {
        await s.put('/api/donors/${widget.initial!['id']}', body);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final title = widget.mode == 'me'
        ? (isNew ? 'Become a donor' : 'Edit donor profile')
        : (isNew ? 'Add donor' : 'Edit donor');
    const gap = SizedBox(height: 14);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (isNew && widget.mode == 'me')
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: brandRed.withValues(alpha: .06),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'You can donate if you are 18–65 years old, weigh at least 45 kg, and your last donation was 3 months ago (4 months for women).',
                ),
              ),
            TextFormField(
              controller: c['full_name'],
              decoration: field('Full name *'),
              textCapitalization: TextCapitalization.words,
              validator: requiredField,
            ),
            gap,
            TextFormField(
              controller: c['phone'],
              decoration: field('Phone *', hint: '98XXXXXXXX'),
              keyboardType: TextInputType.phone,
              validator: phoneCheck,
            ),
            gap,
            Text(
              'Blood group *',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            FormField<String>(
              initialValue: group,
              validator: (_) =>
                  group == null ? 'Choose your blood group' : null,
              builder: (st) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GroupPicker(
                    value: group,
                    onChanged: (g) {
                      setState(() => group = g);
                      st.didChange(g);
                    },
                  ),
                  if (st.hasError)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        st.errorText!,
                        style: const TextStyle(color: brandRed, fontSize: 12),
                      ),
                    ),
                ],
              ),
            ),
            gap,
            DropdownButtonFormField<String>(
              initialValue: gender,
              decoration: field('Gender *'),
              items: const [
                DropdownMenuItem(value: 'Male', child: Text('Male')),
                DropdownMenuItem(value: 'Female', child: Text('Female')),
                DropdownMenuItem(value: 'Other', child: Text('Other')),
              ],
              onChanged: (v) => setState(() => gender = v),
              validator: (v) => v == null ? 'Required' : null,
            ),
            gap,
            Row(
              children: [
                Expanded(
                  child: DateField(
                    label: 'Date of birth *',
                    value: dob,
                    clearable: false,
                    last: DateTime(now.year - 16, now.month, now.day),
                    first: DateTime(now.year - 90),
                    onChanged: (v) => setState(() => dob = v),
                    validator: (_) => dob == null ? 'Required' : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: c['weight_kg'],
                    decoration: field('Weight (kg) *'),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    validator: (v) {
                      final w = double.tryParse(v ?? '');
                      if (w == null) return 'Required';
                      return (w <= 20 || w >= 250)
                          ? 'Weight in kg, e.g. 60'
                          : null;
                    },
                  ),
                ),
              ],
            ),
            gap,
            Autocomplete<String>(
              initialValue: TextEditingValue(text: c['district']!.text),
              optionsBuilder: (v) =>
                  v.text.isEmpty ? const [] : matchDistricts(v.text),
              onSelected: (v) => c['district']!.text = v,
              fieldViewBuilder: (ctx, ctl, focus, onSubmit) => TextFormField(
                controller: ctl,
                focusNode: focus,
                decoration: field('District *'),
                textCapitalization: TextCapitalization.words,
                onChanged: (v) => c['district']!.text = v,
                validator: requiredField,
              ),
            ),
            gap,
            TextFormField(
              controller: c['address'],
              decoration: field('Area / tole', hint: 'e.g. Baneshwor, ward 10'),
            ),
            gap,
            TextFormField(
              controller: c['email'],
              decoration: field('Email'),
              keyboardType: TextInputType.emailAddress,
            ),
            gap,
            DateField(
              label: 'Last donation date',
              value: lastDonation,
              last: now,
              onChanged: (v) => setState(() => lastDonation = v),
            ),
            gap,
            TextFormField(
              controller: c['emergency_contact'],
              decoration: field('Emergency contact phone'),
              keyboardType: TextInputType.phone,
            ),
            gap,
            TextFormField(
              controller: c['medical_notes'],
              decoration: field(
                'Health notes',
                hint: 'Medicines, illness, tattoo or surgery in last 6 months',
              ),
              maxLines: 2,
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Available to donate'),
              subtitle: const Text('Turn off if you are sick or travelling'),
              value: available,
              onChanged: (v) => setState(() => available = v),
            ),
            if (isNew && widget.mode == 'me')
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                  'People who need blood can find me by first name, blood group and district. My phone number is shared only when I accept their ask.',
                ),
                value: consent,
                onChanged: (v) => setState(() => consent = v ?? false),
              ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(error!, style: const TextStyle(color: brandRed)),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: saving ? null : save,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
              ),
              child: saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      isNew
                          ? (widget.mode == 'me'
                                ? 'Register as donor'
                                : 'Add donor')
                          : 'Save changes',
                    ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

/// Post a blood request.
class RequestFormScreen extends StatefulWidget {
  const RequestFormScreen({super.key, this.group});
  final String? group;
  @override
  State<RequestFormScreen> createState() => _RequestFormScreenState();
}

class _RequestFormScreenState extends State<RequestFormScreen> {
  final _form = GlobalKey<FormState>();
  final patient = TextEditingController(),
      hospital = TextEditingController(),
      district = TextEditingController(),
      contactName = TextEditingController(),
      contactPhone = TextEditingController(),
      reason = TextEditingController();
  String? group;
  int units = 1;
  String component = 'Whole blood', urgency = 'Normal';
  String? neededBy;
  bool saving = false;
  String? error;

  @override
  void initState() {
    super.initState();
    group = widget.group;
    final u = Session.I.user ?? {};
    contactName.text = u['full_name'] ?? '';
    contactPhone.text = u['phone'] ?? '';
  }

  Future<void> save() async {
    setState(() => error = null);
    if (!_form.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      final r = await Session.I.post('/api/requests', {
        'patient_name': patient.text.trim(),
        'blood_group': group,
        'units': units,
        'component': component,
        'hospital': hospital.text.trim(),
        'district': district.text.trim(),
        'contact_name': contactName.text.trim(),
        'contact_phone': contactPhone.text.trim(),
        'urgency': urgency,
        'needed_by': neededBy,
        'reason': reason.text.trim(),
      }) as Json;
      if (mounted) Navigator.pop(context, r);
    } catch (e) {
      setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 14);
    return Scaffold(
      appBar: AppBar(title: const Text('Request blood')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Blood group needed *',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            FormField<String>(
              initialValue: group,
              validator: (_) =>
                  group == null ? 'Choose the patient\'s blood group' : null,
              builder: (st) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GroupPicker(
                    value: group,
                    onChanged: (g) {
                      setState(() => group = g);
                      st.didChange(g);
                    },
                  ),
                  if (st.hasError)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        st.errorText!,
                        style: const TextStyle(color: brandRed, fontSize: 12),
                      ),
                    ),
                  if (group != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Safe donor groups: ${Session.I.compatibleFor(group!).join(', ')}',
                        style: TextStyle(color: Colors.grey.shade700),
                      ),
                    ),
                ],
              ),
            ),
            gap,
            TextFormField(
              controller: patient,
              decoration: field('Patient name *'),
              textCapitalization: TextCapitalization.words,
              validator: requiredField,
            ),
            gap,
            Row(
              children: [
                Text(
                  'Units (bags)',
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
                const Spacer(),
                IconButton.outlined(
                  onPressed: units > 1 ? () => setState(() => units--) : null,
                  icon: const Icon(Icons.remove),
                  tooltip: 'Fewer',
                ),
                SizedBox(
                  width: 44,
                  child: Text(
                    '$units',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton.outlined(
                  onPressed: units < 20 ? () => setState(() => units++) : null,
                  icon: const Icon(Icons.add),
                  tooltip: 'More',
                ),
              ],
            ),
            gap,
            DropdownButtonFormField<String>(
              initialValue: component,
              decoration: field('Component'),
              items: [
                for (final x in [
                  'Whole blood',
                  'Packed red cells',
                  'Platelets',
                  'Plasma',
                ])
                  DropdownMenuItem(value: x, child: Text(x)),
              ],
              onChanged: (v) => setState(() => component = v!),
            ),
            gap,
            Text('How urgent?', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'Normal', label: Text('Normal')),
                ButtonSegment(value: 'Urgent', label: Text('Urgent')),
                ButtonSegment(value: 'Critical', label: Text('Critical')),
              ],
              selected: {urgency},
              onSelectionChanged: (s) => setState(() => urgency = s.first),
            ),
            gap,
            TextFormField(
              controller: hospital,
              decoration: field('Hospital *'),
              textCapitalization: TextCapitalization.words,
              validator: requiredField,
            ),
            gap,
            Autocomplete<String>(
              optionsBuilder: (v) =>
                  v.text.isEmpty ? const [] : matchDistricts(v.text),
              onSelected: (v) => district.text = v,
              fieldViewBuilder: (ctx, ctl, focus, onSubmit) => TextFormField(
                controller: ctl,
                focusNode: focus,
                decoration: field('District *'),
                textCapitalization: TextCapitalization.words,
                onChanged: (v) => district.text = v,
                validator: requiredField,
              ),
            ),
            gap,
            DateField(
              label: 'Needed by',
              value: neededBy,
              first: DateTime.now().subtract(const Duration(days: 1)),
              onChanged: (v) => setState(() => neededBy = v),
            ),
            gap,
            TextFormField(
              controller: reason,
              decoration: field(
                'Reason',
                hint: 'Surgery, accident, delivery, thalassemia…',
              ),
            ),
            gap,
            TextFormField(
              controller: contactName,
              decoration: field('Contact person *'),
              textCapitalization: TextCapitalization.words,
              validator: requiredField,
            ),
            gap,
            TextFormField(
              controller: contactPhone,
              decoration: field('Contact phone *'),
              keyboardType: TextInputType.phone,
              validator: phoneCheck,
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(error!, style: const TextStyle(color: brandRed)),
              ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: saving ? null : save,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
              ),
              child: saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Post request'),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

/// Staff: record that a donor gave one unit.
Future<bool> recordDonation(
  BuildContext context,
  Json donor, {
  int? requestId,
}) async {
  final hb = TextEditingController(), loc = TextEditingController();
  String date = isoDate(DateTime.now());
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: const Text('Record donation'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${donor['full_name']} · ${donor['blood_group']}'),
              const SizedBox(height: 4),
              Text(
                requestId != null
                    ? 'This unit goes to request #$requestId.'
                    : 'This unit goes into stock and expires in 35 days.',
                style: TextStyle(color: Colors.grey.shade700),
              ),
              const SizedBox(height: 14),
              DateField(
                label: 'Donation date',
                value: date,
                last: DateTime.now(),
                clearable: false,
                onChanged: (v) => set(() => date = v ?? date),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: hb,
                decoration: field('Hemoglobin (g/dL)'),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
              ),
              const SizedBox(height: 12),
              TextField(controller: loc, decoration: field('Location / camp')),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Record 1 unit'),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return false;
  try {
    await Session.I.post('/api/donations', {
      'donor_id': donor['id'],
      'request_id': ?requestId,
      'donated_on': date,
      'hemoglobin': hb.text.trim(),
      'location': loc.text.trim(),
    });
    if (context.mounted) {
      showMsg(context, 'Donation recorded. Thank you, ${donor['full_name']}!');
    }
    return true;
  } catch (e) {
    if (context.mounted) showMsg(context, e, error: true);
    return false;
  }
}
