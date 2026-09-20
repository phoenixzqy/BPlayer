import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../shared/widgets/common.dart';
import 'session_controller.dart';

class SessionView extends StatelessWidget {
  const SessionView({super.key, required this.session});
  final SessionController session;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) => ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          'Account & privacy',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 20),
        const Text(
          'An account is optional. The demo and your own files always work without login.',
        ),
        const SizedBox(height: 20),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.shield_outlined),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Bilibili · ${session.state.name}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  session.message ??
                      'Scan a QR code in the official Bilibili app to start a secure session.',
                ),
                if (session.qrUrl != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Center(
                      child: Semantics(
                        label: 'Bilibili login QR code',
                        child: Container(
                          color: Colors.white,
                          padding: const EdgeInsets.all(10),
                          child: QrImageView(data: session.qrUrl!, size: 200),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      onPressed: () => perform(context, session.begin),
                      icon: const Icon(Icons.qr_code),
                      label: const Text('New login QR'),
                    ),
                    OutlinedButton(
                      onPressed: () => perform(context, session.restore),
                      child: const Text('Check saved session'),
                    ),
                    TextButton(
                      onPressed: () => perform(context, session.logout),
                      child: const Text('Log out locally'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        const Text(
          'Session credentials are kept in platform secure storage, never in your library database or application logs. Cookies are sent only to the Bilibili API and passport hosts, not media CDNs.',
        ),
        const SizedBox(height: 16),
        const Text(
          'Automatic session renewal is not implemented. If your session expires, log in again. No real account login has been verified without a human scan.',
        ),
        const Divider(height: 36),
        Text(
          'Prototype boundaries',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        const Text(
          'Bilibili offline downloads are disabled because content download rights cannot be established. Native background audio, headset/lock-screen controls, and mobile lifecycle behavior are not yet validated.',
        ),
      ],
    ),
  );
}
