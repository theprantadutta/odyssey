import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../common/theme/app_sizes.dart';
import '../../../../common/theme/app_typography.dart';
import '../../../../common/theme/odyssey_tokens.dart';
import '../../../../common/utils/validators.dart';
import '../../../../common/widgets/odyssey/dialogs.dart';
import '../../../../common/widgets/odyssey/odyssey.dart';
import '../guest_prompts.dart';
import '../providers/auth_provider.dart';
import '../widgets/auth_scaffold.dart';

/// Sign in — screen 3b.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key, this.onRegisterTap});

  final VoidCallback? onRegisterTap;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _emailFocusNode = FocusNode();
  final _passwordFocusNode = FocusNode();

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _emailFocusNode.dispose();
    _passwordFocusNode.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (!_formKey.currentState!.validate()) {
      HapticFeedback.lightImpact();
      return;
    }

    try {
      await ref
          .read(authProvider.notifier)
          .login(
            email: _emailController.text.trim(),
            password: _passwordController.text,
          );
      await _returnIfSignedIn();
    } catch (e) {
      if (mounted) {
        HapticFeedback.heavyImpact();
        showOdysseyError(context, 'That did not work. Please try again.', error: e);
      }
    }
  }

  /// Goes back to where a guest opened this from.
  ///
  /// The router moves people off this screen when it is the page they are on,
  /// but a guest's is pushed on top of the app, which the router leaves alone.
  ///
  /// The frame lets the router finish the refresh signing in set off. Popped
  /// before that, the refresh puts this screen straight back.
  Future<void> _returnIfSignedIn() async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !ref.read(authProvider).isAuthenticated) return;
    final router = GoRouter.of(context);
    if (router.canPop()) router.pop();
  }

  Future<void> _handleContinueAsGuest() async {
    final confirmed = await confirmContinueAsGuest(context);
    if (!confirmed || !mounted) return;
    HapticFeedback.mediumImpact();
    // The router takes it from here: onboarding first, then home.
    await ref
        .read(authProvider.notifier)
        .continueAsGuest(source: 'login');
  }

  Future<void> _handleGoogleSignIn() async {
    try {
      final needsLinking = await ref
          .read(authProvider.notifier)
          .signInWithGoogle();
      if (needsLinking && mounted) {
        await showAccountLinkingSheet(context: context, ref: ref);
      }
      await _returnIfSignedIn();
    } catch (e) {
      if (mounted) {
        HapticFeedback.heavyImpact();
        showOdysseyError(context, 'That did not work. Please try again.', error: e);
      }
    }
  }

  Future<void> _handleAppleSignIn() async {
    try {
      final needsLinking = await ref
          .read(authProvider.notifier)
          .signInWithApple();
      if (needsLinking && mounted) {
        await showAccountLinkingSheet(
          context: context,
          ref: ref,
          providerName: 'Apple',
        );
      }
      await _returnIfSignedIn();
    } catch (e) {
      if (mounted) {
        HapticFeedback.heavyImpact();
        showOdysseyError(context, 'That did not work. Please try again.', error: e);
      }
    }
  }

  /// Sign in with Apple is only offered on Apple platforms.
  bool get _showAppleButton =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  @override
  Widget build(BuildContext context) {
    final t = context.odyssey;
    final authState = ref.watch(authProvider);
    final isBusy =
        authState.isLoading ||
        authState.isGoogleLoading ||
        authState.isAppleLoading;

    return AuthScaffold(
      headline: 'Welcome\nback.',
      subtitle: 'Sign in and pick the journey back up.',
      // The Google sheet closes well before the session exists, and the
      // form behind it is inert in the meantime. Say so rather than look
      // frozen.
      busy: isBusy,
      busyLabel: 'Signing you in',
      form: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FieldCard(
              label: 'Email',
              controller: _emailController,
              focusNode: _emailFocusNode,
              hint: 'you@example.com',
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              validator: Validators.email,
              onSubmitted: (_) => _passwordFocusNode.requestFocus(),
            ),
            const SizedBox(height: AppSizes.space12),
            FieldCard(
              label: 'Password',
              controller: _passwordController,
              focusNode: _passwordFocusNode,
              hint: '••••••••',
              obscureText: true,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              validator: Validators.password,
              onSubmitted: (_) => _handleLogin(),
            ),
            const SizedBox(height: AppSizes.space12),
            Align(
              alignment: Alignment.centerRight,
              child: Pressable(
                onTap: () => showOdysseyMessage(
                  context,
                  'Password reset is coming. Sign in with Google or Apple in '
                  'the meantime.',
                ),
                borderRadius: BorderRadius.circular(AppSizes.radiusChipXs),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSizes.space8,
                    vertical: AppSizes.space4,
                  ),
                  child: Text(
                    'Forgot password?',
                    style: AppTypography.caption.copyWith(color: t.ink2),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSizes.space20),
            // Lime in both themes here, matching the onboarding call to
            // action — this is still the brand's way in.
            PillButton(
              label: 'Sign in',
              style: PillStyle.brand,
              isLoading: authState.isLoading,
              onPressed: isBusy ? null : _handleLogin,
            ),
          ],
        ),
      ),
      onGoogle: isBusy ? null : _handleGoogleSignIn,
      onApple: _showAppleButton ? (isBusy ? null : _handleAppleSignIn) : null,
      googleLoading: authState.isGoogleLoading,
      appleLoading: authState.isAppleLoading,
      footerPrompt: 'New here? ',
      footerAction: 'Create an account',
      onFooterTap: widget.onRegisterTap,
      onContinueAsGuest:
          authState.isGuest || isBusy ? null : _handleContinueAsGuest,
    );
  }
}
