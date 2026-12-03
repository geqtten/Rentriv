import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/ui/theme.dart';
import '../../../core/ui/widgets.dart';
import '../bloc/session_bloc.dart';
import '../data/session_repository.dart';
import '../model/session.dart';

enum EntryRole {
  owner('Владелец', 'owner'),
  employee('Сотрудник', 'employee');

  const EntryRole(this.title, this.key);
  final String title;
  final String key;
}

enum EntryMode { role, login, register, invite, recovery, reset }

class SignIn extends StatefulWidget {
  const SignIn({super.key, this.invitation});
  final String? invitation;

  @override
  State<SignIn> createState() => _SignInState();
}

class _SignInState extends State<SignIn> {
  final email = TextEditingController();
  final password = TextEditingController();
  final name = TextEditingController();
  final company = TextEditingController();
  final code = TextEditingController();
  EntryRole role = EntryRole.owner;
  EntryMode mode = EntryMode.role;
  EntryMode previousMode = EntryMode.role;
  bool obscure = true, remember = true;
  bool demo = false;
  bool recovery = false;
  bool submitting = false;
  String? notice;

  @override
  void initState() {
    super.initState();
    if (widget.invitation case final value? when value.isNotEmpty) {
      role = EntryRole.employee;
      mode = EntryMode.invite;
      code.text = value;
    }
    const showDemo = bool.fromEnvironment('ENABLE_DEMO', defaultValue: true);
    demo = showDemo;
    _capabilities();
  }

  Future<void> _capabilities() async {
    try {
      final options = await context.read<SessionRepository>().options();
      if (mounted) {
        setState(() {
          demo = options.demo;
          recovery = options.recovery;
        });
      }
    } on Object {
      // Sign-in remains available while the options request is unreachable.
    }
  }

  @override
  void dispose() {
    for (final controller in [email, password, name, company, code]) {
      controller.dispose();
    }
    super.dispose();
  }

  void select(EntryMode value) {
    context.read<SessionBloc>().add(const SessionErrorDismissed());
    setState(() {
      previousMode = mode;
      mode = value;
      notice = null;
    });
  }

  Future<void> submit() async {
    final session = context.read<SessionBloc>();
    if (mode == EntryMode.recovery || mode == EntryMode.reset) {
      setState(() {
        notice = null;
        submitting = true;
      });
      try {
        final reset = mode == EntryMode.reset;
        final repository = context.read<SessionRepository>();
        if (reset) {
          await repository.resetPassword(code.text.trim(), password.text);
        } else {
          await repository.requestRecovery(email.text.trim());
        }
        if (!mounted) return;
        setState(() {
          mode = reset ? EntryMode.login : EntryMode.reset;
          notice = reset
              ? 'Пароль обновлён. Теперь можно войти.'
              : 'Если аккаунт существует, код восстановления придёт на почту.';
          password.clear();
          code.clear();
        });
      } catch (error) {
        if (mounted) setState(() => notice = error.toString());
      } finally {
        if (mounted) setState(() => submitting = false);
      }
      return;
    }
    final action = switch (mode) {
      EntryMode.register => SignInAction.register,
      EntryMode.invite => SignInAction.acceptInvitation,
      _ => SignInAction.login,
    };
    session.add(
      SessionSignInRequested(
        SignInForm(
          action: action,
          role: role.key,
          email: email.text.trim(),
          password: password.text,
          name: name.text.trim(),
          organization: company.text.trim(),
          invitationToken: code.text.trim(),
          remember: mode != EntryMode.login || remember,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SessionBloc>().state;
    final busy = state.loading || submitting;
    final theme = Theme.of(context).textTheme;
    final choosingRole = mode == EntryMode.role;
    final title = switch (mode) {
      EntryMode.role => 'Как вы пользуетесь Rentriv?',
      EntryMode.register => 'Создайте организацию',
      EntryMode.invite => 'Вход по приглашению',
      EntryMode.recovery || EntryMode.reset => 'Восстановление пароля',
      EntryMode.login => role == EntryRole.owner ? 'Войти в организацию' : 'Войти в команду',
    };
    final button = switch (mode) {
      EntryMode.register => 'Создать организацию',
      EntryMode.invite => 'Принять приглашение',
      EntryMode.recovery => 'Отправить код',
      EntryMode.reset => 'Установить пароль',
      _ => 'Войти',
    };
    final credentials = mode != EntryMode.recovery;
    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context)
                  .copyWith(overscroll: false, scrollbars: false),
              child: SingleChildScrollView(
                key: ValueKey(mode),
                physics: const ClampingScrollPhysics(),
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 26),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        if (!choosingRole) ...[
                          IconButton.filledTonal(
                            onPressed: busy
                                ? null
                                : () => select(switch (mode) {
                                    EntryMode.login => EntryMode.role,
                                    EntryMode.register || EntryMode.invite => previousMode,
                                    _ => EntryMode.login,
                                  }),
                            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
                            tooltip: 'Назад',
                          ),
                          const SizedBox(width: 8),
                        ],
                        Text('Rentriv', style: theme.titleLarge),
                      ],
                    ),
                    const SizedBox(height: 32),
                    Text(
                      choosingRole ? 'НАЧАЛО РАБОТЫ' : role.title.toUpperCase(),
                      style: const TextStyle(
                        color: accent,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: .5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(title, style: theme.headlineLarge),
                    const SizedBox(height: 8),
                    Text(
                      switch (mode) {
                        EntryMode.role => 'Выберите роль, чтобы войти в своё рабочее пространство.',
                        EntryMode.login =>
                          role == EntryRole.owner
                              ? 'Войдите с рабочей почтой, чтобы управлять организацией.'
                              : 'Используйте рабочую почту или приглашение от владельца.',
                        EntryMode.register => 'Укажите название организации и рабочую почту.',
                        EntryMode.invite => 'Введите код, который вам отправил владелец.',
                        EntryMode.recovery => 'Введите рабочую почту, чтобы получить код.',
                        EntryMode.reset => 'Введите код из письма и новый пароль.',
                      },
                      style: const TextStyle(color: muted),
                    ),
                    const SizedBox(height: 18),
                    if (choosingRole) ...[
                      for (final entry in EntryRole.values.reversed) ...[
                        Surface(
                          onTap: busy
                              ? null
                              : () {
                                  role = entry;
                                  select(EntryMode.login);
                                },
                          child: Row(
                            children: [
                              Expanded(child: Text(entry.title, style: theme.titleMedium)),
                              const SizedBox(width: 8),
                              const Icon(Icons.chevron_right, color: accent),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ] else ...[
                      if (mode == EntryMode.register || mode == EntryMode.invite) ...[
                        TextField(
                          controller: name,
                          enabled: !busy,
                          textCapitalization: TextCapitalization.words,
                          decoration: InputDecoration(
                            labelText: mode == EntryMode.invite ? 'Имя для нового аккаунта' : 'Имя',
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (mode == EntryMode.register) ...[
                        TextField(
                          controller: company,
                          enabled: !busy,
                          decoration: const InputDecoration(
                            labelText: 'Название организации',
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (mode == EntryMode.invite || mode == EntryMode.reset) ...[
                        TextField(
                          controller: code,
                          enabled: !busy,
                          autocorrect: false,
                          decoration: InputDecoration(
                            labelText: mode == EntryMode.invite
                                ? 'Код приглашения'
                                : 'Код из письма',
                          ),
                        ),
                        const SizedBox(height: 12),
                      ] else ...[
                        TextField(
                          controller: email,
                          enabled: !busy,
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.email],
                          autocorrect: false,
                          decoration: const InputDecoration(
                            labelText: 'Рабочая почта',
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (credentials)
                        TextField(
                          controller: password,
                          enabled: !busy,
                          obscureText: obscure,
                          onSubmitted: busy ? null : (_) => submit(),
                          autofillHints: [
                            mode == EntryMode.login
                                ? AutofillHints.password
                                : AutofillHints.newPassword,
                          ],
                          decoration: InputDecoration(
                            labelText: 'Пароль',
                            helperText: mode == EntryMode.login
                                ? null
                                : 'Новый пароль от 8 символов, включая цифру и спецсимвол.',
                            helperMaxLines: 3,
                            suffixIcon: IconButton(
                              tooltip: obscure ? 'Показать пароль' : 'Скрыть пароль',
                              onPressed: () => setState(() => obscure = !obscure),
                              icon: Icon(
                                obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                              ),
                            ),
                          ),
                        ),
                      if (mode == EntryMode.login)
                        Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                onTap: busy ? null : () => setState(() => remember = !remember),
                                child: Row(
                                  children: [
                                    Checkbox(
                                      value: remember,
                                      onChanged: busy
                                          ? null
                                          : (value) => setState(() => remember = value!),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    const Flexible(
                                      child: Text(
                                        'Запомнить меня',
                                        style: TextStyle(color: muted, fontSize: 12),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (recovery)
                              TextButton(
                                onPressed: busy ? null : () => select(EntryMode.recovery),
                                child: const Text(
                                  'Забыли пароль?',
                                  style: TextStyle(color: accent, fontSize: 12),
                                ),
                              ),
                          ],
                        ),
                      if (notice != null || state.error != null) ...[
                        const SizedBox(height: 12),
                        Notice(notice ?? state.error!, danger: notice == null),
                      ],
                      const SizedBox(height: 15),
                      FilledButton(
                        onPressed: busy ? null : submit,
                        child: busy
                            ? const SizedBox.square(
                                dimension: 23,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Text(button),
                      ),
                    ],
                    if (choosingRole || mode == EntryMode.login) ...[
                      const SizedBox(height: 12),
                      if (choosingRole || role == EntryRole.owner)
                        FilledButton.tonal(
                          onPressed: busy
                              ? null
                              : () {
                                  role = EntryRole.owner;
                                  select(EntryMode.register);
                                },
                          child: const Text('Создать организацию'),
                        ),
                      if (choosingRole) const SizedBox(height: 8),
                      if (choosingRole || role == EntryRole.employee)
                        FilledButton.tonal(
                          onPressed: busy
                              ? null
                              : () {
                                  role = EntryRole.employee;
                                  select(EntryMode.invite);
                                },
                          child: const Text('Присоединиться по приглашению'),
                        ),
                      if (demo) ...[
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: busy
                              ? null
                              : () => context.read<SessionBloc>().add(
                                  SessionSignInRequested(
                                    SignInForm(
                                      action: SignInAction.demo,
                                      role: role.key,
                                    ),
                                  ),
                                ),
                          child: const Text('Продолжить в демо'),
                        ),
                      ],
                      if (choosingRole && state.error != null) ...[
                        const SizedBox(height: 12),
                        Notice(state.error!, danger: true),
                      ],
                    ],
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
