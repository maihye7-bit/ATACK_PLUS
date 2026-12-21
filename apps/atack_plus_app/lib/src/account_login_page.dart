import 'package:atack_plus/src/account_auth_service.dart';
import 'package:atack_plus/l10n/app_localizations.dart';
import 'package:atack_plus/src/app_design_system.dart';
import 'package:atack_plus/src/seller_identity.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AccountLoginPage extends StatefulWidget {
  const AccountLoginPage({
    required this.authGateway,
    required this.onAuthenticated,
    super.key,
  });

  final AccountAuthGateway authGateway;
  final ValueChanged<AuthenticatedAccount> onAuthenticated;

  @override
  State<AccountLoginPage> createState() => _AccountLoginPageState();
}

class _AccountLoginPageState extends State<AccountLoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _ownerLogin = false;
  bool _obscurePassword = true;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _emailController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting || !_formKey.currentState!.validate()) return;
    setState(() => _isSubmitting = true);
    try {
      final account = _ownerLogin
          ? await widget.authGateway.signInOwner(
              email: _emailController.text.trim(),
              password: _passwordController.text,
            )
          : await widget.authGateway.signInSeller(
              phone: _phoneController.text.trim(),
              password: _passwordController.text,
            );
      if (mounted) widget.onAuthenticated(account);
    } on AccountAuthFailure catch (error) {
      _showError(error.message);
    } on FormatException catch (error) {
      _showError(error.message);
    } on PostgrestException {
      if (mounted) {
        _showError(AppLocalizations.of(context).loginConnectionError);
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 900;
          final form = Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: _buildCard(),
              ),
            ),
          );
          if (!wide) return form;
          return Row(
            children: [
              const Expanded(flex: 5, child: _BrandPanel()),
              Expanded(flex: 6, child: form),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCard() {
    return Card(
      elevation: 0,
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        side: const BorderSide(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _CompactBrand(),
              const SizedBox(height: 24),
              Text(
                _ownerLogin ? AppLocalizations.of(context).loginTitleOwner : AppLocalizations.of(context).loginTitleSeller,
                key: const Key('login-title'),
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 16),
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(value: false, label: Text(AppLocalizations.of(context).loginSegmentSeller)),
                  ButtonSegment(value: true, label: Text(AppLocalizations.of(context).loginSegmentOwner)),
                ],
                selected: {_ownerLogin},
                onSelectionChanged: _isSubmitting
                    ? null
                    : (selection) {
                        setState(() => _ownerLogin = selection.single);
                      },
              ),
              const SizedBox(height: 22),
              if (_ownerLogin) ...[
                Text(
                  AppLocalizations.of(context).loginEmailLabel,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 9),
                TextFormField(
                  key: const Key('owner-email-field'),
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.email],
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.left,
                  decoration: InputDecoration(
                    hintText: AppLocalizations.of(context).loginEmailHint,
                    prefixIcon: Icon(Icons.email_outlined),
                  ),
                  validator: (value) {
                    if (!_ownerLogin) return null;
                    final email = value?.trim() ?? '';
                    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                        .hasMatch(email)) {
                      return AppLocalizations.of(context).loginEmailInvalid;
                    }
                    return null;
                  },
                ),
              ] else ...[
                Text(
                  AppLocalizations.of(context).loginPhoneLabel,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 9),
                TextFormField(
                  key: const Key('phone-field'),
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.left,
                  decoration: InputDecoration(
                    hintText: AppLocalizations.of(context).loginPhoneHint,
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                  validator: (value) {
                    if (!_ownerLogin) {
                      try {
                        SellerIdentity.normalizePhone(value ?? '');
                      } on FormatException {
                        return AppLocalizations.of(context).loginPhoneInvalid;
                      }
                    }
                    return null;
                  },
                ),
              ],
              const SizedBox(height: 18),
              Text(
                AppLocalizations.of(context).loginPasswordLabel,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 9),
              TextFormField(
                key: const Key('password-field'),
                controller: _passwordController,
                obscureText: _obscurePassword,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  hintText: AppLocalizations.of(context).loginPasswordHint,
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    key: const Key('password-visibility-toggle'),
                    tooltip: _obscurePassword
                        ? AppLocalizations.of(context).loginPasswordShow
                        : AppLocalizations.of(context).loginPasswordHide,
                    onPressed: () {
                      setState(() => _obscurePassword = !_obscurePassword);
                    },
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
                validator: (value) {
                  if (value == null || value.isEmpty) return AppLocalizations.of(context).loginPasswordRequired;
                  return null;
                },
              ),
              const SizedBox(height: 24),
              SizedBox(
                height: 54,
                child: FilledButton(
                  key: const Key('login-submit'),
                  onPressed: _isSubmitting ? null : _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: AtackPlusBrand.brandColor,
                    foregroundColor: AppColors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          AppLocalizations.of(context).loginSubmit,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                AppLocalizations.of(context).loginFooter,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 12,
                  height: 1.6,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompactBrand extends StatelessWidget {
  const _CompactBrand();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _BrandMark(size: 66),
        SizedBox(height: 14),
        Text(
          'ATACK PLUS',
          style: TextStyle(
            color: AppColors.dark,
            fontSize: 24,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.2,
          ),
        ),
        SizedBox(height: 5),
        Text(
          AppLocalizations.of(context).brandSubtitle,
          style: TextStyle(color: AppColors.textSecondary),
        ),
      ],
    );
  }
}

class _BrandPanel extends StatelessWidget {
  const _BrandPanel();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.dark,
      padding: const EdgeInsets.all(48),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _BrandMark(size: 78, inverse: true),
          SizedBox(height: 28),
          Text(
            'ATACK PLUS',
            style: TextStyle(
              color: Colors.white,
              fontSize: 34,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.4,
            ),
          ),
          SizedBox(height: 16),
          Text(
            AppLocalizations.of(context).brandPanelText,
            style: TextStyle(
              color: AppColors.glass,
              fontSize: 18,
              height: 1.8,
            ),
          ),
        ],
      ),
    );
  }
}

class _BrandMark extends StatelessWidget {
  const _BrandMark({required this.size, this.inverse = false});

  final double size;
  final bool inverse;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: inverse
            ? Colors.white.withValues(alpha: 0.12)
            : AtackPlusBrand.brandColor,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Icon(
        Icons.store_mall_directory_outlined,
        size: size * 0.55,
        color: Colors.white,
      ),
    );
  }
}

abstract final class AtackPlusBrand {
  static const Color brandColor = AppColors.primaryStrong;
}
