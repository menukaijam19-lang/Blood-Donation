import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'forms.dart';
import 'widgets.dart';

// web client id from the Firebase project (the server checks tokens are for this id)
const _serverClientId =
    '75489241225-uetv2cfrumpneqou282fmfnjd18h1ojh.apps.googleusercontent.com';

bool _ready = false;

/// Shows the Google account picker and returns an ID token, or null if cancelled.
Future<String?> googleIdToken() async {
  final g = GoogleSignIn.instance;
  if (!_ready) {
    await g.initialize(serverClientId: _serverClientId);
    _ready = true;
  }
  try {
    final account = await g.authenticate();
    final token = account.authentication.idToken;
    await g.signOut(); // so the picker shows again next time
    return token;
  } on GoogleSignInException catch (e) {
    if (e.code == GoogleSignInExceptionCode.canceled) return null;
    throw 'Google sign-in failed. Check your internet and try again.';
  }
}

/// Login screen button. New users are sent to [CompleteProfileScreen].
Future<void> continueWithGoogle(BuildContext context) async {
  final token = await googleIdToken();
  if (token == null || !context.mounted) return;
  final res = await Session.I.googleLogin(token);
  if (res == null || !context.mounted) return; // logged in
  await Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => CompleteProfileScreen(signup: res)),
  );
}

class GoogleButton extends StatelessWidget {
  const GoogleButton({super.key, required this.onPressed, this.label});
  final VoidCallback? onPressed;
  final String? label;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(50),
        side: BorderSide(color: Colors.grey.shade400),
        foregroundColor: Colors.black87,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text(
            'G',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: Color(0xFF4285F4),
            ),
          ),
          const SizedBox(width: 10),
          Text(label ?? 'Continue with Google'),
        ],
      ),
    );
  }
}

class CompleteProfileScreen extends StatefulWidget {
  const CompleteProfileScreen({super.key, required this.signup});
  final Json signup;
  @override
  State<CompleteProfileScreen> createState() => _CompleteProfileScreenState();
}

class _CompleteProfileScreenState extends State<CompleteProfileScreen> {
  final _form = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.signup['name'] ?? '');
  final phone = TextEditingController(),
      district = TextEditingController(),
      tole = TextEditingController(),
      password = TextEditingController();
  bool busy = false, existing = false;
  String? error;

  Future<void> save() async {
    setState(() => error = null);
    if (!_form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      final address = [
        tole.text.trim(),
        district.text.trim(),
      ].where((s) => s.isNotEmpty).join(', ');
      await Session.I.completeGoogle(
        widget.signup['signup_token'] as String,
        name.text.trim(),
        phone.text.trim(),
        address,
        password: existing ? password.text : null,
      );
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          if (e.code == 'phone_exists') existing = true;
          error = e.message;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 14);
    return Scaffold(
      appBar: AppBar(title: const Text('Complete your profile')),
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
                    Text(
                      'Signed in as ${widget.signup['email']}',
                      style: TextStyle(color: Colors.grey.shade700),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'A few details so donors and the blood bank can reach you.',
                    ),
                    const SizedBox(height: 20),
                    TextFormField(
                      controller: name,
                      decoration: field('Full name *'),
                      textCapitalization: TextCapitalization.words,
                      validator: requiredField,
                    ),
                    gap,
                    TextFormField(
                      controller: phone,
                      decoration: field('Phone number *', hint: '98XXXXXXXX'),
                      keyboardType: TextInputType.phone,
                      validator: phoneCheck,
                      onChanged: (_) {
                        if (existing) setState(() => existing = false);
                      },
                    ),
                    if (existing) ...[
                      gap,
                      TextFormField(
                        controller: password,
                        obscureText: true,
                        decoration: field('Password of your old account *'),
                        validator: requiredField,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Forgot it? Ask the blood bank staff for a temporary password.',
                        style: TextStyle(
                          color: Colors.grey.shade600,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    gap,
                    Autocomplete<String>(
                      optionsBuilder: (v) =>
                          v.text.isEmpty ? const [] : matchDistricts(v.text),
                      onSelected: (v) => district.text = v,
                      fieldViewBuilder: (ctx, ctl, focus, _) => TextFormField(
                        controller: ctl,
                        focusNode: focus,
                        decoration: field('District *'),
                        textCapitalization: TextCapitalization.words,
                        onChanged: (v) => district.text = v,
                        validator: requiredField,
                      ),
                    ),
                    gap,
                    TextFormField(
                      controller: tole,
                      decoration: field(
                        'Area / tole',
                        hint: 'e.g. Baneshwor, ward 10',
                      ),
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
                      onPressed: busy ? null : save,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                      ),
                      child: busy
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Save and continue'),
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
