import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'main.dart';
import 'room.dart';

String _ch(dynamic s) {
  final t = (s ?? '').toString();
  return t.isEmpty ? '?' : t.characters.first;
}

class RoomsPage extends StatefulWidget {
  const RoomsPage({super.key});
  @override
  State<RoomsPage> createState() => _RoomsPageState();
}

class _RoomsPageState extends State<RoomsPage> {
  late final Stream<List<Map<String, dynamic>>> _rooms =
      db.from('rooms').stream(primaryKey: ['id']).eq('active', true);

  Future<void> _create() async {
    final t = TextEditingController();
    final title = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('غرفة جديدة'),
        content: TextField(
            controller: t,
            autofocus: true,
            maxLength: 40,
            decoration: const InputDecoration(hintText: 'اسم الغرفة')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(d, t.text.trim()),
              child: const Text('إنشاء')),
        ],
      ),
    );
    if (title == null || title.isEmpty) return;
    try {
      final p = await myProfile();
      final r = await db
          .from('rooms')
          .insert({'owner': uid, 'title': title, 'owner_name': p['name']})
          .select()
          .single();
      if (mounted) {
        Navigator.push(context,
            MaterialPageRoute(builder: (_) => RoomScreen(room: r)));
      }
    } catch (e) {
      if (mounted) snack(context, errMsg(e));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('الغرف الصوتية')),
        floatingActionButton: FloatingActionButton.extended(
            onPressed: _create,
            icon: const Icon(Icons.add),
            label: const Text('غرفة')),
        body: StreamBuilder<List<Map<String, dynamic>>>(
          stream: _rooms,
          builder: (c, s) {
            if (s.hasError) return Center(child: Text(errMsg(s.error!)));
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            final l = [...s.data!]
              ..sort((a, b) =>
                  (b['created_at'] as String).compareTo(a['created_at'] as String));
            if (l.isEmpty) return const Center(child: Text('لا توجد غرف الآن، أنشئ أول غرفة'));
            return ListView.builder(
              itemCount: l.length,
              itemBuilder: (c, i) => ListTile(
                leading: CircleAvatar(child: Text(_ch(l[i]['owner_name']))),
                title: Text(l[i]['title']),
                subtitle: Text('المضيف: ${l[i]['owner_name']}'),
                trailing: const Icon(Icons.graphic_eq, color: Colors.greenAccent),
                onTap: () => Navigator.push(
                    c,
                    MaterialPageRoute(
                        builder: (_) => RoomScreen(room: l[i]))),
              ),
            );
          },
        ),
      );
}

class AgencyPage extends StatefulWidget {
  const AgencyPage({super.key});
  @override
  State<AgencyPage> createState() => _AgencyPageState();
}

class _AgencyPageState extends State<AgencyPage> {
  bool loading = true, owner = false;
  String? err;
  Map<String, dynamic> p = {};
  Map<String, dynamic>? ag;
  List<Map<String, dynamic>> hosts = [];
  final nameC = TextEditingController(), codeC = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      err = null;
    });
    try {
      p = await myProfile();
      final o = await db.from('agencies').select().eq('owner', uid).maybeSingle();
      owner = o != null;
      ag = o;
      hosts = [];
      if (o != null) {
        hosts = List<Map<String, dynamic>>.from(await db
            .from('profiles')
            .select('id,name,host_status,diamonds,num_id')
            .eq('agency_id', o['id']));
      } else if (p['agency_id'] != null) {
        ag = await db.from('agencies').select().eq('id', p['agency_id']).maybeSingle();
      }
    } catch (e) {
      err = errMsg(e);
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _rpc(String fn, Map<String, dynamic> params) async {
    try {
      await db.rpc(fn, params: params);
    } catch (e) {
      if (mounted) snack(context, errMsg(e));
    }
    _load();
  }

  Widget _body() {
    if (err != null) {
      return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(err!),
        FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
      ]));
    }
    if (ag == null && p['agency_id'] == null) {
      return ListView(padding: const EdgeInsets.all(16), children: [
        Card(
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(children: [
                  const Text('إنشاء وكالة'),
                  TextField(
                      controller: nameC,
                      decoration: const InputDecoration(labelText: 'اسم الوكالة')),
                  const SizedBox(height: 8),
                  FilledButton(
                      onPressed: () {
                        final n = nameC.text.trim();
                        if (n.isNotEmpty) _rpc('create_agency', {'p_name': n});
                      },
                      child: const Text('إنشاء')),
                ]))),
        Card(
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(children: [
                  const Text('الانضمام كمضيف بكود وكالة'),
                  TextField(
                      controller: codeC,
                      decoration: const InputDecoration(labelText: 'كود الوكالة')),
                  const SizedBox(height: 8),
                  FilledButton(
                      onPressed: () {
                        final c = codeC.text.trim();
                        if (c.isNotEmpty) _rpc('join_agency', {'p_code': c});
                      },
                      child: const Text('إرسال طلب انضمام')),
                ]))),
      ]);
    }
    if (!owner) {
      final ok = p['host_status'] == 'approved';
      return ListView(padding: const EdgeInsets.all(16), children: [
        Card(
            child: ListTile(
                title: Text(ag?['name'] ?? 'وكالة'),
                subtitle: Text(ok ? 'أنت مضيف معتمد' : 'طلبك قيد المراجعة'))),
        if (ok)
          Card(child: ListTile(title: const Text('الألماس'), trailing: Text('💎 ${p['diamonds']}'))),
        OutlinedButton(
            onPressed: () => _rpc('leave_agency', {}),
            child: const Text('مغادرة الوكالة')),
      ]);
    }
    final total = hosts
        .where((h) => h['host_status'] == 'approved')
        .fold<int>(0, (a, h) => a + (h['diamonds'] as int));
    return ListView(padding: const EdgeInsets.all(16), children: [
      Card(
          child: ListTile(
        title: Text(ag!['name']),
        subtitle: Text('الكود: ${ag!['code']}\nإجمالي ألماس المضيفين: 💎 $total'),
        isThreeLine: true,
        trailing: IconButton(
            icon: const Icon(Icons.copy),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: ag!['code']));
              snack(context, 'تم نسخ الكود');
            }),
      )),
      const Padding(
          padding: EdgeInsets.all(8), child: Text('المضيفون وطلبات الانضمام')),
      if (hosts.isEmpty) const Center(child: Text('لا يوجد مضيفون بعد')),
      for (final h in hosts)
        Card(
            child: ListTile(
          leading: CircleAvatar(child: Text(_ch(h['name']))),
          title: Text(h['name']),
          subtitle: Text(h['host_status'] == 'approved'
              ? 'معتمد • 💎 ${h['diamonds']}'
              : 'بانتظار الموافقة'),
          trailing: h['host_status'] == 'pending'
              ? Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                      icon: const Icon(Icons.check, color: Colors.greenAccent),
                      onPressed: () =>
                          _rpc('approve_host', {'p_host': h['id'], 'p_ok': true})),
                  IconButton(
                      icon: const Icon(Icons.close, color: Colors.redAccent),
                      onPressed: () =>
                          _rpc('approve_host', {'p_host': h['id'], 'p_ok': false})),
                ])
              : null,
        )),
    ]);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('الوكالة'), actions: [
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh))
        ]),
        body: loading ? const Center(child: CircularProgressIndicator()) : _body(),
      );
}

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  Map<String, dynamic>? p;
  String? err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      p = await myProfile();
      err = null;
    } catch (e) {
      err = errMsg(e);
    }
    if (mounted) setState(() {});
  }

  Future<void> _claim() async {
    try {
      final ok = await db.rpc('claim_daily');
      if (mounted) {
        snack(context, ok == true ? 'تمت إضافة 100 عملة' : 'المكافأة اليومية مستلمة، عد لاحقًا');
      }
    } catch (e) {
      if (mounted) snack(context, errMsg(e));
    }
    _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('حسابي')),
        body: err != null
            ? Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(err!),
                FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
              ]))
            : p == null
                ? const Center(child: CircularProgressIndicator())
                : ListView(padding: const EdgeInsets.all(16), children: [
                    ListTile(
                        leading: CircleAvatar(child: Text(_ch(p!['name']))),
                        title: Text(p!['name']),
                        subtitle: Text('المعرّف: ${p!['num_id']}')),
                    Card(
                        child: ListTile(
                            title: const Text('العملات'),
                            trailing: Text('🪙 ${p!['coins']}'))),
                    Card(
                        child: ListTile(
                            title: const Text('الألماس'),
                            trailing: Text('💎 ${p!['diamonds']}'))),
                    FilledButton.icon(
                        onPressed: _claim,
                        icon: const Icon(Icons.card_giftcard),
                        label: const Text('مكافأة يومية: 100 عملة')),
                    const SizedBox(height: 12),
                    OutlinedButton(
                        onPressed: () => db.auth.signOut(),
                        child: const Text('تسجيل الخروج')),
                  ]),
      );
}
