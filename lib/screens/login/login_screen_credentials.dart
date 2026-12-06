import 'dart:async';
import 'dart:developer';

import 'package:material_ui/material_ui.dart';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import 'package:fladder/models/account_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/auth_provider.dart';
import 'package:fladder/providers/seerr_api_provider.dart';
import 'package:fladder/providers/settings/network_settings_provider.dart';
import 'package:fladder/providers/shared_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/routes/auto_router.gr.dart';
import 'package:fladder/screens/login/lock_screen.dart';
import 'package:fladder/screens/login/login_code_dialog.dart';
import 'package:fladder/screens/login/login_user_grid.dart';
import 'package:fladder/screens/login/widgets/advanced_login_options_dialog.dart';
import 'package:fladder/screens/login/widgets/connect_link_dialog.dart';
import 'package:fladder/screens/login/widgets/discover_servers_widget.dart';
import 'package:fladder/screens/login/widgets/verify_local_code_dialog.dart';
import 'package:fladder/screens/settings/widgets/network_security_dialog.dart';
import 'package:fladder/screens/shared/animated_fade_size.dart';
import 'package:fladder/screens/shared/fladder_notification_overlay.dart';
import 'package:fladder/screens/shared/outlined_text_field.dart';
import 'package:fladder/services/local_network_permission.dart';
import 'package:fladder/util/auth_service.dart';
import 'package:fladder/util/deep_link_helper.dart';
import 'package:fladder/util/fladder_config.dart';
import 'package:fladder/util/localization_helper.dart';

class LoginScreenCredentials extends ConsumerStatefulWidget {
  final AuthLinkData? authLinkData;
  const LoginScreenCredentials({
    this.authLinkData,
    super.key,
  });

  @override
  ConsumerState<ConsumerStatefulWidget> createState() => _LoginScreenCredentialsState();
}

class _LoginScreenCredentialsState extends ConsumerState<LoginScreenCredentials> {
  TextEditingController serverTextController = TextEditingController(text: '');
  TextEditingController usernameController = TextEditingController();
  TextEditingController passwordController = TextEditingController();
  final FocusNode focusNode = FocusNode();

  bool loggingIn = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (widget.authLinkData != null) {
        loginUsingAuthLink(widget.authLinkData!);
      }
    });
  }

  Future<void> loginUsingAuthLink(AuthLinkData link) async {
    final pendingLink = link;
    serverTextController.text = pendingLink.serverUrl;
    usernameController.text = pendingLink.userName;
    passwordController.text = pendingLink.password ?? "";
    try {
      await ref.read(authProvider.notifier).setServer(pendingLink.serverUrl);
      if (!mounted) return;
      final serverLoginModel = ref.read(authProvider).serverLoginModel;
      final hasError = ref.read(authProvider).errorMessage != null;
      if (serverLoginModel == null || hasError) {
        return;
      }
      if (passwordController.text.isNotEmpty) {
        await loginUsingCredentials();
      } else {
        focusNode.requestFocus();
      }
    } catch (e) {
      log("Error during auto-login with auth link: $e");
      if (mounted) {
        FladderSnack.show(context.localized.error, context: context);
      }
    } finally {
      if (mounted && loggingIn) {
        setState(() {
          loggingIn = false;
        });
      }
    }
  }

  @override
  void dispose() {
    serverTextController.dispose();
    usernameController.dispose();
    passwordController.dispose();
    focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final existingUsers = ref.watch(authProvider.select((value) => value.accounts));
    final otherCredentials = existingUsers.map((e) => e.credentials).toList();
    final serverCredentials = ref.watch(authProvider.select((value) => value.serverLoginModel));
    final users = serverCredentials?.accounts ?? [];
    final provider = ref.read(authProvider.notifier);
    final loading = ref.watch(authProvider.select((value) => value.loading));
    final hasBaseUrl = ref.watch(authProvider.select((value) => value.hasBaseUrl));
    final urlError = ref.watch(authProvider.select((value) => value.errorMessage));
    final hasQuickConnect = ref.watch(authProvider.select((value) => value.serverLoginModel?.hasQuickConnect ?? false));
    final networkSettings = ref.watch(networkSettingsProvider);
    final hasNetworkOverrides =
        networkSettings.allowSelfSignedCerts || networkSettings.customHeaders.isNotEmpty;

    ref.listen(
      authProvider.select((value) => value.serverLoginModel),
      (previous, next) {
        if (next?.tempCredentials.url.isNotEmpty == true) {
          serverTextController.text = next?.tempCredentials.url ?? "";
        }
      },
    );

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      spacing: 16,
      children: [
        IntrinsicHeight(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: IconButton.filledTonal(
                  onPressed: () => provider.goUserSelect(),
                  icon: const Icon(
                    IconsaxPlusLinear.arrow_left_2,
                  ),
                ),
              ),
              if (!hasBaseUrl)
                Expanded(
                  child: OutlinedTextField(
                    controller: serverTextController,
                    onSubmitted: (value) => provider.setServer(value),
                    autoFillHints: const [AutofillHints.url],
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    textInputAction: TextInputAction.go,
                    label: context.localized.server,
                    errorText: urlError,
                  ),
                ),
              AspectRatio(
                aspectRatio: 1,
                child: Tooltip(
                  message: 'Network & Security (TLS / Headers)',
                  waitDuration: const Duration(seconds: 1),
                  child: IconButton.filledTonal(
                    style: hasNetworkOverrides
                        ? IconButton.styleFrom(
                            backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                            foregroundColor: Theme.of(context).colorScheme.onPrimaryContainer,
                          )
                        : null,
                    onPressed: () => showNetworkSecurityDialog(context),
                    icon: const Icon(
                      IconsaxPlusLinear.security_user,
                    ),
                  ),
                ),
              ),
              AspectRatio(
                aspectRatio: 1,
                child: Tooltip(
                  message: context.localized.retrievePublicListOfUsers,
                  waitDuration: const Duration(seconds: 1),
                  child: IconButton.filled(
                    onPressed: () => provider.setServer(serverTextController.text),
                    icon: const Icon(
                      IconsaxPlusLinear.refresh,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (serverCredentials == null)
          Column(
            mainAxisSize: MainAxisSize.max,
            spacing: 8,
            children: [
              DiscoverServersWidget(
                serverCredentials: otherCredentials,
                onPressed: (info) => provider.setServer(info.address),
              ),
              FilledButton(
                onPressed: () {
                  showConnectLinkDialog(
                    context,
                    (link) => loginUsingAuthLink(link),
                  );
                },
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(context.localized.connectWithAuthLink),
                    const SizedBox(width: 8),
                    const Icon(IconsaxPlusBold.link_square),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => showNetworkSecurityDialog(context),
                icon: const Icon(IconsaxPlusLinear.security_user, size: 18),
                label: Text(
                  hasNetworkOverrides
                      ? 'Network & Security (Configured)'
                      : 'Network & Security (TLS / Headers)',
                ),
              ),
            ],
          )
        else ...[
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: 16,
            children: [
              if (loading || users.isNotEmpty)
                AnimatedFadeSize(
                  duration: const Duration(milliseconds: 250),
                  child: loading
                      ? CircularProgressIndicator(key: UniqueKey(), strokeCap: StrokeCap.round)
                      : LoginUserGrid(
                          users: users,
                          onPressed: (value) {
                            usernameController.text = value.name;
                            passwordController.text = "";
                            focusNode.requestFocus();
                            setState(() {});
                          },
                        ),
                ),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Flexible(
                    child: AutofillGroup(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 8,
                        children: [
                          Flexible(
                            child: OutlinedTextField(
                              controller: usernameController,
                              autoFillHints: const [AutofillHints.username],
                              textInputAction: TextInputAction.next,
                              autocorrect: false,
                              onChanged: (value) => setState(() {}),
                              label: context.localized.userName,
                            ),
                          ),
                          Flexible(
                            child: OutlinedTextField(
                              controller: passwordController,
                              autoFillHints: const [AutofillHints.password],
                              keyboardType: TextInputType.visiblePassword,
                              focusNode: focusNode,
                              autocorrect: false,
                              textInputAction: TextInputAction.send,
                              onSubmitted: (value) => enterCredentialsTryLogin?.call(),
                              onChanged: (value) => setState(() {}),
                              label: context.localized.password,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Divider(
                    indent: 32,
                    endIndent: 32,
                  ),
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: FilledButton(
                          onPressed: enterCredentialsTryLogin,
                          child: loggingIn
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                      color: Theme.of(context).colorScheme.inversePrimary, strokeCap: StrokeCap.round),
                                )
                              : Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(context.localized.login),
                                    const SizedBox(width: 8),
                                    const Icon(IconsaxPlusBold.send_1),
                                  ],
                                ),
                        ),
                      ),
                      if (FladderConfig.seerrBaseUrl?.isNotEmpty != true)
                        IconButton.filledTonal(
                          onPressed: () async {
                            final tempSeerrUrl = ref.read(authProvider.select((value) => value.tempSeerrUrl));
                            final result = await showAdvancedLoginOptionsDialog(
                              context,
                              initialSeerrUrl: tempSeerrUrl,
                            );
                            if (result != null) {
                              ref.read(authProvider.notifier).setTempSeerrUrl(result);
                            }
                          },
                          icon: const Icon(IconsaxPlusLinear.setting_3),
                        ),
                    ],
                  ),
                  if (hasQuickConnect)
                    FilledButton(
                      onPressed: () async {
                        try {
                          final result = await ref.read(jellyApiProvider).quickConnectInitiate();
                          if (!context.mounted) return;
                          if (result.body != null) {
                            await openLoginCodeDialog(
                              context,
                              quickConnectInfo: result.body!,
                              onAuthenticated: (dialogContext, secret) async {
                                if (dialogContext.mounted) {
                                  dialogContext.pop();
                                }
                                if (secret.isNotEmpty && mounted) {
                                  await loginUsingSecret(secret);
                                }
                              },
                            );
                          } else {
                            FladderSnack.show(context.localized.quickConnectPostFailed, context: context);
                          }
                        } catch (_) {
                          if (context.mounted) {
                            FladderSnack.show(context.localized.quickConnectPostFailed, context: context);
                          }
                        }
                      },
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(context.localized.quickConnectLoginUsingCode),
                          const SizedBox(width: 8),
                          const Icon(IconsaxPlusBold.scan_barcode),
                        ],
                      ),
                    ),
                ],
              ),
              if (serverCredentials.serverMessage?.isEmpty == false) ...[
                const Divider(),
                SelectableText(
                  serverCredentials.serverMessage ?? "",
                  style: Theme.of(context).textTheme.bodyLarge,
                  textAlign: TextAlign.center,
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }

  Future<void> Function()? get enterCredentialsTryLogin => emptyFields() ? null : () => loginUsingCredentials();

  Future<void> loginUsingCredentials() async {
    if (loggingIn) return;
    setState(() {
      loggingIn = true;
    });

    try {
      final response = await ref.read(authProvider.notifier).authenticateByName(
            usernameController.text,
            passwordController.text,
          );
      if (!mounted) return;

      if (response?.isSuccessful == false) {
        FladderSnack.show(
            "(${response?.base.statusCode}) ${response?.base.reasonPhrase ?? context.localized.somethingWentWrongPasswordCheck}",
            context: context);
        return;
      }

      if (response?.body == null) {
        return;
      }

      final tempSeerrUrl = ref.read(authProvider.select((value) => value.tempSeerrUrl));
      if (tempSeerrUrl != null && tempSeerrUrl.isNotEmpty) {
        await _tryAuthenticateSeerr(tempSeerrUrl);
      }

      if (mounted) {
        await loggedInGoToHome(context, ref);
      }
    } catch (e) {
      log("Error during credential login: $e");
      if (mounted) {
        FladderSnack.show(context.localized.somethingWentWrongPasswordCheck, context: context);
      }
    } finally {
      if (mounted) {
        setState(() {
          loggingIn = false;
        });
      }
    }
  }

  Future<void> _tryAuthenticateSeerr(String seerrUrl) async {
    try {
      final username = usernameController.text.trim();
      final password = passwordController.text;

      final effectiveSeerrUrl = FladderConfig.seerrBaseUrl ?? seerrUrl;
      ref.read(userProvider.notifier).setSeerrServerUrl(effectiveSeerrUrl);

      final tempCookie = ref.read(authProvider.select((value) => value.tempSeerrSessionCookie));
      final cookie = tempCookie ??
          await ref.read(seerrApiProvider).authenticateJellyfin(
                username: username,
                password: password,
              );

      ref.read(userProvider.notifier).setSeerrSessionCookie(cookie);
      ref.read(userProvider.notifier).setSeerrApiKey('');
      ref.read(authProvider.notifier).setTempSeerrSessionCookie(null);

      if (context.mounted) {
        FladderSnack.show(context.localized.seerrLoggedIn, context: context);
      }
    } catch (e) {
      if (context.mounted) {
        FladderSnack.show(
          "${context.localized.seerrAuthenticateLocal}: ${e.toString()}",
          context: context,
        );
      }
    }
  }

  Future<void> loginUsingSecret(String secret) async {
    if (loggingIn) return;
    setState(() {
      loggingIn = true;
    });
    try {
      final response = await FladderSnack.showResponse(
        ref.read(authProvider.notifier).authenticateUsingSecret(secret),
      );
      if (response.isSuccess && mounted) {
        await loggedInGoToHome(context, ref);
      }
    } catch (e) {
      log("Error during quick connect login: $e");
    } finally {
      if (mounted) {
        setState(() {
          loggingIn = false;
        });
      }
    }
  }

  bool emptyFields() => usernameController.text.isEmpty;
}

Future<void> loggedInGoToHome(BuildContext context, WidgetRef ref, {PageRouteInfo? redirect}) async {
  ref.read(lockScreenActiveProvider.notifier).update((state) => false);
  if (context.mounted) {
    final router = context.router;
    await router.replaceAll([const DashboardRoute()]);
    if (redirect != null) {
      await router.push(redirect);
    }
  }
}

Future<void> _handleLogin(BuildContext context, AccountModel user, WidgetRef ref, {PageRouteInfo? redirect}) async {
  await ref.read(authProvider.notifier).switchUser();
  await ref.read(sharedUtilityProvider).updateAccountInfo(user.copyWith(
        lastUsed: DateTime.now(),
      ));
  ref.read(userProvider.notifier).updateUser(user.copyWith(lastUsed: DateTime.now()));

  await ensureLocalNetworkPermissions(
    [user.credentials.url, user.credentials.localUrl],
    context,
  );

  loggedInGoToHome(context, ref, redirect: redirect);
}

void tapLoggedInAccount(BuildContext context, AccountModel user, WidgetRef ref, {PageRouteInfo? redirect}) async {
  Future<void> loginFunction(AccountModel effectiveUser) =>
      _handleLogin(context, effectiveUser, ref, redirect: redirect);
  switch (user.authMethod) {
    case Authentication.autoLogin:
      await loginFunction(user);
      break;
    case Authentication.biometrics:
      final authenticated = await AuthService.authenticateUser(context, user);
      if (authenticated && context.mounted) {
        await loginFunction(user);
      }
      break;
    case Authentication.passcode:
    case Authentication.pattern:
      var resolvedUser = user;
      final verified = await verifyLocalCodeHashed(
        context,
        user,
        onMigrated: (upgraded) async {
          resolvedUser = upgraded;
          await ref.read(sharedUtilityProvider).updateAccountInfo(upgraded);
        },
      );
      if (verified && context.mounted) {
        await loginFunction(resolvedUser);
      }
      break;
    case Authentication.none:
      await loginFunction(user);
      break;
  }
}
