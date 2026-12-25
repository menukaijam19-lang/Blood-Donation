import 'dart:math' as math;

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

/// White pill button with the Google "G", as Google's sign-in guidelines suggest.
class GoogleButton extends StatelessWidget {
  const GoogleButton({super.key, required this.onPressed, this.busy = false});
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(28);
    return Semantics(
      button: true,
      label: 'Continue with Google',
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        elevation: 0,
        child: InkWell(
          onTap: busy ? null : onPressed,
          borderRadius: radius,
          child: Ink(
            height: 54,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: radius,
              border: Border.all(color: const Color(0xFFDADCE0)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0F000000),
                  blurRadius: 6,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      )
                    : const GoogleLogo(size: 22),
                const SizedBox(width: 12),
                Text(
                  busy ? 'Signing in…' : 'Continue with Google',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1F1F1F),
                    letterSpacing: 0.1,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The four-colour Google "G", drawn so no image file is needed.
class GoogleLogo extends StatelessWidget {
  const GoogleLogo({super.key, this.size = 20});
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _GPainter());
}

class _GPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, stroke = w * 0.22;
    final box = Rect.fromLTWH(stroke / 2, stroke / 2, w - stroke, w - stroke);
    Paint pen(int c) => Paint()
      ..color = Color(c)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    double deg(double d) => d * math.pi / 180;
    canvas.drawArc(box, deg(-140), deg(100), false, pen(0xFFEA4335)); // red
    canvas.drawArc(box, deg(145), deg(75), false, pen(0xFFFBBC05)); // yellow
    canvas.drawArc(box, deg(45), deg(100), false, pen(0xFF34A853)); // green
    canvas.drawArc(box, deg(0), deg(45), false, pen(0xFF4285F4)); // blue
    canvas.drawRect(
      Rect.fromLTWH(w / 2, w / 2 - stroke / 2, w / 2, stroke),
      Paint()..color = const Color(0xFF4285F4),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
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
      tole = TextEditingController();
  bool busy = false;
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
      );
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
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
                    ),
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
