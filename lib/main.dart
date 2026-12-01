import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'pages.dart';

const supaUrl = String.fromEnvironment('SUPABASE_URL');
const supaKey = String.fromEnvironment('SUPABASE_ANON_KEY');
const agoraAppId = String.fromEnvironment('AGORA_APP_ID');
bool get configured => supaUrl.isNotEmpty && supaKey.isNotEmpty && agoraAppId.isNotEmpty;
SupabaseClient get db => Supabase.instance.client;
String get uid => db.auth.currentUser!.id;

Future<Map<String, dynamic>> myProfile() async =>
    await db.from('profiles').select().eq('id', uid).single();

void snack(BuildContext c, String m) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

String errMsg(Object e) => e is PostgrestException
    ? e.message
    : e is AuthException
        ? e.message
        : 'حدث خطأ، تحقق من الاتصال بالإنترنت';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (configured) await Supabase.initialize(url: supaUrl, anonKey: supaKey);
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Voice Live',
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF7C4DFF), brightness: Brightness.dark),
        ),
        home: configured ? const AuthGate() : const SetupScreen(),
      );
}

class SetupScreen extends StatelessWidget {
  const SetupScreen({super.key});
  @override
  Widget build(BuildContext context) => const Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'التطبيق غير مُهيّأ.\nأضف الأسرار SUPABASE_URL و SUPABASE_ANON_KEY و AGORA_APP_ID في GitHub Secrets ثم أعد البناء.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});
  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
        stream: db.auth.onAuthStateChange,
        builder: (c, _) => db.auth.currentSession == null
            ? const AuthScreen()
            : const HomeScreen(),
      );
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final email = TextEditingController();
  final pass = TextEditingController();
  final name = TextEditingController();
  bool login = true, loading = false;
  String? err;

  Future<void> _submit() async {
    final e = email.text.trim(), p = pass.text, n = name.text.trim();
    if (e.isEmpty || p.length < 6 || (!login && n.isEmpty)) {
      setState(() => err = 'أكمل الحقول (كلمة المرور 6 أحرف على الأقل)');
      return;
    }
    setState(() {
      loading = true;
      err = null;
    });
    try {
      if (login) {
        await db.auth.signInWithPassword(email: e, password: p);
      } else {
        final r = await db.auth.signUp(email: e, password: p, data: {'name': n});
        if (r.session == null && mounted) {
          setState(() => err = 'تم إنشاء الحساب. أكّد بريدك ثم سجّل الدخول.');
          login = true;
        }
      }
    } catch (x) {
      if (mounted) setState(() => err = errMsg(x));
    }
    if (mounted) setState(() => loading = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.mic, size: 64),
                const SizedBox(height: 8),
                Text(login ? 'تسجيل الدخول' : 'إنشاء حساب',
                    style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 16),
                if (!login)
                  TextField(
                      controller: name,
                      decoration: const InputDecoration(
                          labelText: 'الاسم', border: OutlineInputBorder())),
                if (!login) const SizedBox(height: 12),
                TextField(
                    controller: email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                        labelText: 'البريد الإلكتروني',
                        border: OutlineInputBorder())),
                const SizedBox(height: 12),
                TextField(
                    controller: pass,
                    obscureText: true,
                    decoration: const InputDecoration(
                        labelText: 'كلمة المرور', border: OutlineInputBorder())),
                if (err != null)
                  Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(err!,
                          style: const TextStyle(color: Colors.orangeAccent))),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: loading ? null : _submit,
                    child: loading
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(login ? 'دخول' : 'تسجيل'),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    login = !login;
                    err = null;
                  }),
                  child: Text(login ? 'ليس لديك حساب؟ سجّل' : 'لديك حساب؟ ادخل'),
                ),
              ],
            ),
          ),
        ),
      );
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int i = 0;
  static const pages = [RoomsPage(), AgencyPage(), ProfilePage()];
  @override
  Widget build(BuildContext context) => Scaffold(
        body: pages[i],
        bottomNavigationBar: NavigationBar(
          selectedIndex: i,
          onDestinationSelected: (v) => setState(() => i = v),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.mic), label: 'الغرف'),
            NavigationDestination(icon: Icon(Icons.business), label: 'الوكالة'),
            NavigationDestination(icon: Icon(Icons.person), label: 'حسابي'),
          ],
        ),
      );
}
