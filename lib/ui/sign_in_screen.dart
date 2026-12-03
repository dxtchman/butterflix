import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/demo.dart';
import '../core/jellyfin.dart';
import '../core/models.dart';
import '../core/plex.dart';
import '../core/state.dart';
import '../theme/butterflix_theme.dart';
import 'common.dart';

enum _Flow { choose, embyFamily, plex }

/// Adding a server. Shown full screen on first launch (welcome) and from
/// Settings afterwards.
class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key, this.welcome = false});

  final bool welcome;

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  _Flow _flow = _Flow.choose;

  void _done() {
    if (!widget.welcome && mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final body = switch (_flow) {
      _Flow.choose => _Choose(
        welcome: widget.welcome,
        onPick: (f) => setState(() => _flow = f),
        onDemo: () async {
          await ref.read(accountsProvider.notifier).add(DemoServer.demoAccount);
          _done();
        },
      ),
      _Flow.embyFamily => _EmbyFamilyFlow(onDone: _done),
      _Flow.plex => _PlexFlow(onDone: _done),
    };
    final canGoBack = _flow != _Flow.choose || !widget.welcome;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: LookBackground(
        child: SafeArea(
          child: Stack(
            children: [
              Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 64, 24, 32),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: body),
                  ),
                ),
              ),
              if (canGoBack)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: IconButton(
                    tooltip: 'Back',
                    icon: Icon(Icons.arrow_back_rounded, color: look.text),
                    onPressed: () =>
                        _flow == _Flow.choose ? Navigator.of(context).maybePop() : setState(() => _flow = _Flow.choose),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Choose extends StatelessWidget {
  const _Choose({required this.welcome, required this.onPick, required this.onDemo});

  final bool welcome;
  final ValueChanged<_Flow> onPick;
  final VoidCallback onDemo;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ButterflixWordmark(size: 40),
        const SizedBox(height: 12),
        Text(
          welcome ? 'One app for your Plex, Jellyfin and Emby servers.' : 'Add another server',
          textAlign: TextAlign.center,
          style: TextStyle(color: look.textDim, fontSize: 16),
        ),
        const SizedBox(height: 36),
        _ChoiceTile(
          icon: Icons.dns_rounded,
          title: 'Jellyfin or Emby',
          subtitle: 'Sign in with the server address',
          onTap: () => onPick(_Flow.embyFamily),
        ),
        const SizedBox(height: 12),
        _ChoiceTile(
          icon: Icons.play_circle_fill_rounded,
          title: 'Plex',
          subtitle: 'Sign in with your Plex account in the browser',
          onTap: () => onPick(_Flow.plex),
        ),
        if (welcome) ...[
          const SizedBox(height: 28),
          TextButton(onPressed: onDemo, child: const Text('Just looking? Try the demo library')),
          Consumer(
            builder: (context, ref, _) => TextButton.icon(
              onPressed: () => ref.read(onboardedProvider.notifier).set(false),
              icon: const Icon(Icons.palette_outlined, size: 18),
              label: const Text('Change look'),
            ),
          ),
        ],
      ],
    );
  }
}

class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({required this.icon, required this.title, required this.subtitle, required this.onTap});

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    return Pressable(
      onTap: onTap,
      radius: look.cardRadius < 8 ? 6 : 18,
      child: Frosted(
        radius: look.cardRadius < 8 ? 6 : 18,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: look.accentGradient == null ? look.accent.withValues(alpha: 0.18) : null,
                  gradient: look.accentGradient,
                  borderRadius: BorderRadius.circular(look.cardRadius < 8 ? 6 : 14),
                ),
                child: Icon(icon, color: look.accentGradient != null ? Colors.white : look.accent),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: TextStyle(color: look.textDim)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: look.textDim),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------- Jellyfin and Emby

class _EmbyFamilyFlow extends ConsumerStatefulWidget {
  const _EmbyFamilyFlow({required this.onDone});

  final VoidCallback onDone;

  @override
  ConsumerState<_EmbyFamilyFlow> createState() => _EmbyFamilyFlowState();
}

class _EmbyFamilyFlowState extends ConsumerState<_EmbyFamilyFlow> {
  final _url = TextEditingController();
  final _user = TextEditingController();
  final _pass = TextEditingController();
  EmbyFamilyProbe? _server;
  bool _quickConnect = false;
  QuickConnectCode? _code;
  Timer? _poll;
  bool _busy = false;
  String? _error;

  EmbyFamilyAuth get _auth => EmbyFamilyAuth(ref.read(clientInfoProvider), ref.read(apiProvider));

  @override
  void dispose() {
    _poll?.cancel();
    _url.dispose();
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() task) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await task();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _probe() => _run(() async {
    final server = await _auth.probe(_url.text);
    final qc = await _auth.quickConnectEnabled(server);
    setState(() {
      _server = server;
      _quickConnect = qc;
    });
  });

  Future<void> _signIn() => _run(() async {
    final account = await _auth.signIn(_server!, _user.text.trim(), _pass.text);
    await ref.read(accountsProvider.notifier).add(account);
    widget.onDone();
  });

  Future<void> _startQuickConnect() => _run(() async {
    final code = await _auth.startQuickConnect(_server!);
    setState(() => _code = code);
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 3), (_) async {
      try {
        final account = await _auth.checkQuickConnect(_server!, code);
        if (account == null) return;
        _poll?.cancel();
        await ref.read(accountsProvider.notifier).add(account);
        widget.onDone();
      } catch (e) {
        _poll?.cancel();
        if (mounted) setState(() => _error = '$e');
      }
    });
  });

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final server = _server;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          server == null ? 'Jellyfin or Emby' : server.serverName,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 6),
        Text(
          server == null
              ? 'Enter the address you use to open your server, like 192.168.0.10:8096 or https://media.example.com.'
              : '${server.kind.label} ${server.version} at ${server.baseUrl}',
          style: TextStyle(color: look.textDim),
        ),
        const SizedBox(height: 24),
        if (server == null) ...[
          TextField(
            controller: _url,
            autofocus: true,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'Server address', prefixIcon: Icon(Icons.link_rounded)),
            onSubmitted: (_) => _probe(),
          ),
          const SizedBox(height: 20),
          FilledButton(onPressed: _busy ? null : _probe, child: Text(_busy ? 'Looking…' : 'Continue')),
        ] else if (_code != null) ...[
          Frosted(
            radius: 18,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Text('Quick Connect code', style: TextStyle(color: look.textDim)),
                  const SizedBox(height: 8),
                  SelectableText(
                    _code!.code,
                    style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w800, letterSpacing: 8),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'In Jellyfin on another device, open your profile → Quick Connect and enter this code. '
                    'Butterflix signs in as soon as you approve it.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: look.textDim),
                  ),
                  const SizedBox(height: 16),
                  const LinearProgressIndicator(),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: () {
              _poll?.cancel();
              setState(() => _code = null);
            },
            child: const Text('Use a password instead'),
          ),
        ] else ...[
          TextField(
            controller: _user,
            autofocus: true,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'Username', prefixIcon: Icon(Icons.person_rounded)),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _pass,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Password', prefixIcon: Icon(Icons.lock_rounded)),
            onSubmitted: (_) => _signIn(),
          ),
          const SizedBox(height: 20),
          FilledButton(onPressed: _busy ? null : _signIn, child: Text(_busy ? 'Signing in…' : 'Sign in')),
          if (_quickConnect) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _busy ? null : _startQuickConnect,
              icon: const Icon(Icons.bolt_rounded),
              label: const Text('Use Quick Connect instead'),
            ),
          ],
          const SizedBox(height: 8),
          TextButton(onPressed: () => setState(() => _server = null), child: const Text('Different server')),
        ],
        if (_error != null) ...[
          const SizedBox(height: 16),
          Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
      ],
    );
  }
}

// -------------------------------------------------------------------- Plex

class _PlexFlow extends ConsumerStatefulWidget {
  const _PlexFlow({required this.onDone});

  final VoidCallback onDone;

  @override
  ConsumerState<_PlexFlow> createState() => _PlexFlowState();
}

class _PlexFlowState extends ConsumerState<_PlexFlow> {
  PlexPin? _pin;
  Timer? _poll;
  String? _token;
  String _userName = '';
  List<PlexServerChoice>? _servers;
  final _chosen = <String>{};
  bool _busy = false;
  String? _error;

  PlexAuth get _auth => PlexAuth(ref.read(clientInfoProvider), ref.read(apiProvider));

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final pin = await _auth.createPin();
      setState(() => _pin = pin);
      await launchUrl(_auth.authPage(pin), mode: LaunchMode.externalApplication);
      var tries = 0;
      _poll?.cancel();
      _poll = Timer.periodic(const Duration(seconds: 2), (_) async {
        if (++tries > 150) {
          _poll?.cancel();
          if (mounted) setState(() => _error = 'The code expired. Try again.');
          return;
        }
        try {
          final token = await _auth.checkPin(pin);
          if (token == null) return;
          _poll?.cancel();
          final name = await _auth.userName(token);
          final servers = await _auth.servers(token);
          if (!mounted) return;
          setState(() {
            _token = token;
            _userName = name;
            _servers = servers;
            _chosen
              ..clear()
              ..addAll(servers.where((s) => s.owned).map((s) => s.clientIdentifier));
            if (_chosen.isEmpty && servers.isNotEmpty) _chosen.add(servers.first.clientIdentifier);
          });
        } catch (e) {
          _poll?.cancel();
          if (mounted) setState(() => _error = '$e');
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final failed = <String>[];
    for (final s in _servers!.where((s) => _chosen.contains(s.clientIdentifier))) {
      final url = await _auth.reachableUrl(s);
      if (url == null) {
        failed.add(s.name);
        continue;
      }
      await ref
          .read(accountsProvider.notifier)
          .add(
            ServerAccount(
              kind: ServerKind.plex,
              serverId: s.clientIdentifier,
              serverName: s.name,
              baseUrl: url,
              userId: _userName,
              userName: _userName,
              token: s.accessToken,
            ),
          );
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (failed.isEmpty) {
      widget.onDone();
    } else {
      setState(() => _error = "Couldn't reach ${failed.join(', ')} from this device.");
    }
  }

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final servers = _servers;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Plex', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 6),
        if (servers == null) ...[
          Text(
            'Butterflix opens plex.tv in your browser. Sign in there and approve Butterflix; your password never passes through this app.',
            style: TextStyle(color: look.textDim),
          ),
          const SizedBox(height: 24),
          if (_pin != null) ...[
            Frosted(
              radius: 18,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Text('Waiting for you to approve in the browser…', style: TextStyle(color: look.textDim)),
                    const SizedBox(height: 8),
                    SelectableText(
                      _pin!.code,
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: 2),
                    ),
                    const SizedBox(height: 12),
                    const LinearProgressIndicator(),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => launchUrl(_auth.authPage(_pin!), mode: LaunchMode.externalApplication),
              child: const Text('Open the page again'),
            ),
          ] else
            FilledButton.icon(
              onPressed: _busy ? null : _start,
              icon: const Icon(Icons.open_in_new_rounded),
              label: const Text('Sign in with Plex'),
            ),
        ] else ...[
          Text('Signed in as $_userName. Pick the servers to add.', style: TextStyle(color: look.textDim)),
          const SizedBox(height: 16),
          if (servers.isEmpty) const Text('This Plex account has no servers.'),
          for (final s in servers)
            CheckboxListTile(
              value: _chosen.contains(s.clientIdentifier),
              onChanged: (v) =>
                  setState(() => v == true ? _chosen.add(s.clientIdentifier) : _chosen.remove(s.clientIdentifier)),
              title: Text(s.name),
              subtitle: Text(s.owned ? 'Your server' : 'Shared with you'),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy || _chosen.isEmpty || _token == null ? null : _add,
            child: Text(_busy ? 'Connecting…' : 'Add ${_chosen.length == 1 ? 'server' : '${_chosen.length} servers'}'),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 16),
          Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
      ],
    );
  }
}

/// "BUTTERFLIX" set in the theme's style.
class ButterflixWordmark extends StatelessWidget {
  const ButterflixWordmark({super.key, this.size = 24, this.align = TextAlign.center});

  final double size;
  final TextAlign align;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final text = Text(
      look.id == 'cinema' ? 'BUTTERFLIX' : 'Butterflix',
      textAlign: align,
      style: TextStyle(
        fontSize: size,
        fontWeight: look.id == 'glass' ? FontWeight.w600 : FontWeight.w900,
        letterSpacing: look.id == 'cinema' ? 1.5 : -0.5,
        color: look.id == 'cinema' ? look.accent : Colors.white,
      ),
    );
    if (look.accentGradient == null) return text;
    return ShaderMask(shaderCallback: (r) => look.accentGradient!.createShader(r), child: text);
  }
}
