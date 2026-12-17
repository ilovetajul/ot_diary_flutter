import 'package:material_ui/material_ui.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../app_theme.dart';
import '../models/user_profile.dart';
import '../services/database_service.dart';
import '../services/registration_recovery_service.dart';
import '../utils/profile_input_validator.dart';
import 'home_screen.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> with TickerProviderStateMixin {
  late TabController _tab;
  bool _loading = false;
  String _err = '';

  final _loginEmail = TextEditingController();
  final _loginPass = TextEditingController();
  bool _loginPassVisible = false;
  bool _recoveringExistingAccount = false;

  final _regName = TextEditingController();
  final _regId = TextEditingController();
  final _regBasic = TextEditingController();
  final _regAllow = TextEditingController();
  final _regRate = TextEditingController();
  final _regEmail = TextEditingController();
  final _regPass = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 2, vsync: this);
    _tab.addListener(() => setState(() => _err = ''));
  }

  @override
  void dispose() {
    _tab.dispose();
    _loginEmail.dispose();
    _loginPass.dispose();
    _regName.dispose();
    _regId.dispose();
    _regBasic.dispose();
    _regAllow.dispose();
    _regRate.dispose();
    _regEmail.dispose();
    _regPass.dispose();
    super.dispose();
  }

  Future<void> _resetPassword() async {
    final email = _loginEmail.text.trim();
    if (!email.contains('@') || email.isEmpty) {
      setState(() => _err = 'লগইন ইমেইল লিখে আবার চেষ্টা করুন।');
      return;
    }
    setState(() => _loading = true);
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      if (mounted) setState(() => _err = 'ইমেইল ঠিক থাকলে পাসওয়ার্ড রিসেট লিংক পাবেন।');
    } on FirebaseAuthException catch (error) {
      if (mounted) setState(() => _err = error.code == 'user-not-found' ? 'ইমেইল ঠিক থাকলে রিসেট লিংক পাবেন।' : 'রিসেট পাঠানো যায়নি। ইন্টারনেট ও ইমেইল পরীক্ষা করুন।');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _login() async {
    if (_loading) return;
    if (_loginEmail.text.isEmpty || _loginPass.text.isEmpty) {
      setState(() => _err = 'ইমেইল ও পাসওয়ার্ড দিন');
      return;
    }

    setState(() {
      _loading = true;
      _err = '';
    });

    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _loginEmail.text.trim(),
        password: _loginPass.text,
      );
      var profile = await DatabaseService.getProfile();
      if (profile == null) {
        profile = await RegistrationRecoveryService.recoverForSignedInUser();
      }
      if (!mounted) return;

      if (profile != null) {
        _recoveringExistingAccount = false;
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => HomeScreen(profile: profile!)),
        );
      } else {
        setState(() {
          _recoveringExistingAccount = true;
          _regEmail.text = FirebaseAuth.instance.currentUser?.email ?? _loginEmail.text.trim();
          _err = 'অ্যাকাউন্টে লগইন হয়েছে, কিন্তু প্রোফাইলের তথ্য পাওয়া যায়নি। নিচের প্রোফাইল উদ্ধার ট্যাবে তথ্য পূরণ করে একই অ্যাকাউন্টে সংরক্ষণ করুন।';
        });
        _tab.animateTo(1);
      }
    } on FirebaseAuthException {
      if (mounted) setState(() => _err = 'ইমেইল বা পাসওয়ার্ড ভুল');
    } catch (error) {
      if (mounted) setState(() => _err = 'প্রোফাইল লোড/পুনরুদ্ধার করা যায়নি। ইন্টারনেট পরীক্ষা করে আবার চেষ্টা করুন।');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }


  Future<void> _recoverExistingProfile() async {
    if (_loading) return;
    final user = FirebaseAuth.instance.currentUser;
    final email = user?.email?.trim() ?? '';
    if (user == null || user.uid.isEmpty || email.isEmpty) {
      setState(() => _err = 'অ্যাকাউন্টের সেশন পাওয়া যায়নি। আবার লগইন করুন।');
      return;
    }
    if (!ProfileInputValidator.isValidName(_regName.text) ||
        !ProfileInputValidator.isValidId(_regId.text)) {
      setState(() => _err = 'নাম ও আইডি নম্বর সঠিকভাবে পূরণ করুন।');
      return;
    }
    final basic = ProfileInputValidator.parseNonNegativeFinite(
      _regBasic.text, max: ProfileInputValidator.maxBasicSalary);
    final allowance = ProfileInputValidator.parseNonNegativeFinite(
      _regAllow.text, max: ProfileInputValidator.maxAllowance);
    final rate = ProfileInputValidator.parseNonNegativeFinite(
      _regRate.text, max: ProfileInputValidator.maxOtRate);
    if (basic == null || allowance == null || rate == null) {
      setState(() => _err = 'মূল বেতন, ভাতা ও OT Rate-এর সঠিক সংখ্যা দিন।');
      return;
    }
    final profile = UserProfile(
      name: _regName.text.trim(),
      idNo: _regId.text.trim(),
      basic: basic,
      allowance: allowance,
      rate: rate,
      email: email,
    );
    setState(() { _loading = true; _err = ''; });
    try {
      // Rebuild only this signed-in UID's missing profile. Existing OT records
      // are not deleted or replaced.
      await DatabaseService.recoverMissingProfile(profile);
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != user.uid) return;
      setState(() => _recoveringExistingAccount = false);
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => HomeScreen(profile: profile)),
      );
    } catch (_) {
      if (mounted) setState(() => _err = 'প্রোফাইল সংরক্ষণ করা যায়নি। ইন্টারনেট পরীক্ষা করে আবার চেষ্টা করুন।');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _register() async {
    if (_loading) return;
    if (!ProfileInputValidator.isValidName(_regName.text) ||
        !ProfileInputValidator.isValidId(_regId.text) ||
        _regEmail.text.trim().isEmpty ||
        _regPass.text.isEmpty) {
      setState(() => _err = 'সব তথ্য পূরণ করুন');
      return;
    }
    if (_regPass.text.length < 6) {
      setState(() => _err = 'পাসওয়ার্ড কমপক্ষে ৬ অক্ষর');
      return;
    }
    final email = _regEmail.text.trim();
    if (!ProfileInputValidator.isValidEmail(email)) {
      setState(() => _err = 'সঠিক ইমেইল ঠিকানা দিন');
      return;
    }
    final basic = ProfileInputValidator.parseNonNegativeFinite(_regBasic.text,max: ProfileInputValidator.maxBasicSalary);
    final allowance = ProfileInputValidator.parseNonNegativeFinite(_regAllow.text,max: ProfileInputValidator.maxAllowance);
    final rate = ProfileInputValidator.parseNonNegativeFinite(_regRate.text,max: ProfileInputValidator.maxOtRate);
    if (basic == null || allowance == null || rate == null) {
      setState(() => _err = 'বেতন ও OT Rate-এর সংখ্যা Firebase-এর অনুমোদিত সীমার মধ্যে দিন');
      return;
    }

    final profile = UserProfile(
      name: _regName.text.trim(),
      idNo: _regId.text.trim(),
      basic: basic,
      allowance: allowance,
      rate: rate,
      email: email,
    );

    setState(() {
      _loading = true;
      _err = '';
    });

    var accountCreated = false;
    try {
      // Save a password-free draft before account creation; bind it to the
      // Firebase UID immediately after successful account creation.
      await RegistrationRecoveryService.saveDraft(email, profile);
      final credential = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: email,
        password: _regPass.text,
      );
      final createdUser = credential.user ?? FirebaseAuth.instance.currentUser;
      final uid = createdUser?.uid;
      accountCreated = uid != null &&
          createdUser?.email?.trim().toLowerCase() == email.toLowerCase();
      if (uid == null) throw StateError('Account UID unavailable');
      await RegistrationRecoveryService.bindDraftToUid(email, uid, profile);
      await DatabaseService.saveProfile(profile);
      await RegistrationRecoveryService.clearDraft(email, uid: uid);
      if (!mounted) return;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => HomeScreen(profile: profile)),
      );
    } on FirebaseAuthException catch (error) {
      // This is the draft created by the current registration attempt.
      // saveDraft refuses to overwrite an older crash-recovery draft.
      if (error.code == 'email-already-in-use') {
        await RegistrationRecoveryService.clearDraft(email);
      }
      if (mounted) {
        setState(() {
          _err = error.code == 'email-already-in-use'
              ? 'এই ইমেইল আগেই ব্যবহৃত'
              : error.message ?? 'সমস্যা হয়েছে';
        });
      }
    } catch (error) {
      // If Firebase account creation succeeded but the first profile write
      // failed, bind/retry once. If still unsuccessful, keep UID draft so
      // the next login can recover the profile safely.
      final user = FirebaseAuth.instance.currentUser;
      if (accountCreated &&
          user?.uid != null &&
          user?.email?.trim().toLowerCase() == email.toLowerCase()) {
        try {
          await RegistrationRecoveryService.bindDraftToUid(email, user!.uid, profile);
          await DatabaseService.saveProfile(profile);
          await RegistrationRecoveryService.clearDraft(email, uid: user.uid);
          if (mounted) {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(builder: (_) => HomeScreen(profile: profile)),
            );
          }
          return;
        } catch (_) {
          // Keep recovery draft for login-time retry.
        }
      }
      if (mounted) {
        setState(() => _err = accountCreated
            ? 'প্রোফাইল সেভ নিশ্চিত হয়নি। একই অ্যাকাউন্টে লগইন করলে UID-ভিত্তিক recovery draft থেকে পুনরুদ্ধারের চেষ্টা হবে।'
            : 'অ্যাকাউন্ট তৈরি করা যায়নি। ইন্টারনেট পরীক্ষা করে আবার চেষ্টা করুন; কোনো পাসওয়ার্ড recovery draft-এ রাখা হয়নি।');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild when the global palette changes.
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const SizedBox(height: 32),
              Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [AppColors.accent, Color(0xFF0097A7)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.accent.withValues(alpha: 0.35),
                      blurRadius: 40,
                      spreadRadius: 4,
                    ),
                  ],
                ),
                child: const Center(
                  child: Text('⚡', style: TextStyle(fontSize: 44)),
                ),
              ),
              const SizedBox(height: 16),
              ShaderMask(
                shaderCallback: (bounds) => LinearGradient(
                  colors: [AppColors.accent, AppColors.gold],
                ).createShader(bounds),
                child: const Text(
                  'OT DIARY',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 6,
                    color: Colors.white,
                  ),
                ),
              ),
              Text(
                'আপনার ওভারটাইম ট্র্যাকার',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.muted,
                  letterSpacing: 1,
                ),
              ),
              const SizedBox(height: 32),
              Container(
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: [
                    Container(
                      margin: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: AppColors.bg2,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: TabBar(
                        controller: _tab,
                        indicator: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              AppColors.accent,
                              AppColors.lightMode.value ? const Color(0xFF087D70) : const Color(0xFF00B89C),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        indicatorSize: TabBarIndicatorSize.tab,
                        labelColor: AppColors.lightMode.value ? Colors.white : Colors.black,
                        unselectedLabelColor: AppColors.muted,
                        labelStyle: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                        dividerColor: Colors.transparent,
                        tabs: [
                          Tab(text: 'লগইন'),
                          Tab(text: _recoveringExistingAccount ? 'প্রোফাইল উদ্ধার' : 'নতুন অ্যাকাউন্ট'),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: _tab.index == 0 ? 280 : 480,
                      child: TabBarView(
                        controller: _tab,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                            child: Column(
                              children: [
                                _field(
                                  _loginEmail,
                                  '📧 ইমেইল',
                                  TextInputType.emailAddress,
                                ),
                                const SizedBox(height: 12),
                                _passField(
                                  _loginPass,
                                  '🔒 পাসওয়ার্ড',
                                  _loginPassVisible,
                                  () => setState(
                                    () => _loginPassVisible =
                                        !_loginPassVisible,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                _submitBtn('লগইন করুন →', _login),
                                TextButton(onPressed: _loading ? null : _resetPassword, child: const Text('পাসওয়ার্ড ভুলে গেছেন?')),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                            child: Column(
                              children: [
                                _field(
                                  _regName,
                                  '👤 আপনার নাম',
                                  TextInputType.name,
                                ),
                                const SizedBox(height: 10),
                                _field(
                                  _regId,
                                  '🪪 আইডি নম্বর',
                                  TextInputType.text,
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: _field(
                                        _regBasic,
                                        '💰 মূল বেতন',
                                        TextInputType.number,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: _field(
                                        _regAllow,
                                        '🎁 ভাতা',
                                        TextInputType.number,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: _field(
                                        _regRate,
                                        '⚡ OT রেট',
                                        TextInputType.number,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                _field(
                                  _regEmail,
                                  '📧 ইমেইল',
                                  TextInputType.emailAddress,
                                ),
                                const SizedBox(height: 10),
                                if (!_recoveringExistingAccount) ...[
                                  _field(
                                    _regPass,
                                    '🔒 পাসওয়ার্ড (৬+ অক্ষর)',
                                    TextInputType.visiblePassword,
                                    obscure: true,
                                  ),
                                  const SizedBox(height: 16),
                                ],
                                _submitBtn(
                                  _recoveringExistingAccount
                                      ? 'প্রোফাইল উদ্ধার করে সেভ করুন →'
                                      : 'অ্যাকাউন্ট তৈরি করুন →',
                                  _recoveringExistingAccount
                                      ? _recoverExistingProfile
                                      : _register,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (_err.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.red.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.red.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Text(
                      _err,
                      style: TextStyle(
                        color: AppColors.red,
                        fontSize: 13,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String hint,
    TextInputType type, {
    bool obscure = false,
  }) {
    return TextField(
      controller: controller,
      keyboardType: type,
      obscureText: obscure,
      style: TextStyle(color: AppColors.text, fontSize: 14),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: AppColors.muted, fontSize: 13),
        filled: true,
        fillColor: AppColors.card2,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 13,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: AppColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: AppColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: AppColors.accent,
            width: 1.5,
          ),
        ),
      ),
    );
  }

  Widget _passField(
    TextEditingController controller,
    String hint,
    bool visible,
    VoidCallback toggle,
  ) {
    return TextField(
      controller: controller,
      obscureText: !visible,
      style: TextStyle(color: AppColors.text, fontSize: 14),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: AppColors.muted, fontSize: 13),
        filled: true,
        fillColor: AppColors.card2,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 13,
        ),
        suffixIcon: IconButton(
          icon: Icon(
            visible ? Icons.visibility_off : Icons.visibility,
            color: AppColors.muted,
            size: 20,
          ),
          onPressed: toggle,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: AppColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: AppColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: AppColors.accent,
            width: 1.5,
          ),
        ),
      ),
    );
  }

  Widget _submitBtn(String label, VoidCallback onTap) {
    return SizedBox(
      width: double.infinity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [AppColors.accent, AppColors.lightMode.value ? const Color(0xFF087D70) : const Color(0xFF00B89C)],
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: AppColors.accent.withValues(alpha: 0.3),
              blurRadius: 20,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ElevatedButton(
          onPressed: _loading ? null : onTap,
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.transparent,
            shadowColor: Colors.transparent,
            padding: const EdgeInsets.symmetric(vertical: 15),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          child: _loading
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.lightMode.value ? Colors.white : Colors.black,
                  ),
                )
              : Text(
                  label,
                  style: TextStyle(
                    color: AppColors.lightMode.value ? Colors.white : Colors.black,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
        ),
      ),
    );
  }
}
