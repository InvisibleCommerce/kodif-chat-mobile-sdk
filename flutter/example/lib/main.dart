import 'package:kodif_chat/kodif_chat.dart';
import 'package:material_ui/material_ui.dart';

// flutter run --dart-define=KODIF_INTEGRATION_ID=… --dart-define=KODIF_ENVIRONMENT=staging
const _integrationId = String.fromEnvironment('KODIF_INTEGRATION_ID', defaultValue: 'YOUR_INTEGRATION_ID');
const _environment = String.fromEnvironment('KODIF_ENVIRONMENT', defaultValue: 'development');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  KodifChat.configure(
    _integrationId,
    environment: switch (_environment) {
      'production' => KodifChatEnvironment.production,
      'staging' => KodifChatEnvironment.staging,
      _ => KodifChatEnvironment.development,
    },
  );
  KodifChat.voiceEnabled = true;
  KodifChat.customContext = {'app': 'kodif-chat-flutter-example'};
  // Anonymous shopper. A signed-in app fetches a JWT signed by its backend here:
  // KodifChat.tokenProvider = () => myBackend.chatToken();
  runApp(const ExampleApp());
}

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) => const MaterialApp(home: HomeScreen());
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _unread = KodifChat.unreadCount;
  String _status = '';

  @override
  void initState() {
    super.initState();
    KodifChat.listener = KodifChatListener(
      onUnreadCountChanged: (count) => setState(() => _unread = count),
      onUnavailable: () => setState(() => _status = 'Chat is unavailable'),
    );
    // From the first screen, not at launch.
    KodifChat.preload();
  }

  @override
  void dispose() {
    KodifChat.listener = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Kodif Chat')),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FilledButton(
              onPressed: () {
                setState(() => _status = '');
                KodifChat.open();
              },
              child: Text(_unread > 0 ? 'Chat with us ($_unread)' : 'Chat with us'),
            ),
            const SizedBox(height: 16),
            Text(_status),
          ],
        ),
      ),
    );
  }
}
