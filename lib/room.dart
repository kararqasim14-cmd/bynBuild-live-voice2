import 'dart:async';
import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'main.dart';

const gifts = [
  ('وردة', 10, '🌹'),
  ('قلب', 50, '💖'),
  ('سيارة', 200, '🏎️'),
  ('صاروخ', 500, '🚀'),
];

class RoomScreen extends StatefulWidget {
  final Map<String, dynamic> room;
  const RoomScreen({super.key, required this.room});
  @override
  State<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<RoomScreen> {
  RtcEngine? eng;
  Map<String, dynamic>? me;
  int numId = 0;
  bool joined = false, muted = false, broadcaster = false, closing = false;
  String? err;
  Set<int> speaking = {};
  DateTime seatAt = DateTime(2000);
  StreamSubscription? _roomSub;
  final chat = TextEditingController();

  String get rid => widget.room['id'];
  bool get isOwner => widget.room['owner'] == uid;

  late final Stream<List<Map<String, dynamic>>> _seats =
      db.from('seats').stream(primaryKey: ['id']).eq('room_id', rid);
  late final Stream<List<Map<String, dynamic>>> _msgs = db
      .from('messages')
      .stream(primaryKey: ['id'])
      .eq('room_id', rid)
      .order('created_at', ascending: false)
      .limit(80);

  @override
  void initState() {
    super.initState();
    _init();
    _roomSub = db
        .from('rooms')
        .stream(primaryKey: ['id'])
        .eq('id', rid)
        .listen((r) {
      if (!closing && mounted && r.isNotEmpty && r.first['active'] == false) {
        closing = true;
        snack(context, 'تم إغلاق الغرفة');
        Navigator.pop(context);
      }
    }, onError: (_) {});
  }

  Future<void> _init() async {
    try {
      final p = await myProfile();
      me = p;
      numId = p['num_id'] as int;
      final e = createAgoraRtcEngine();
      eng = e;
      await e.initialize(RtcEngineContext(
          appId: agoraAppId,
          channelProfile: ChannelProfileType.channelProfileLiveBroadcasting));
      e.registerEventHandler(RtcEngineEventHandler(
        onJoinChannelSuccess: (c, t) {
          if (mounted) setState(() => joined = true);
        },
        onAudioVolumeIndication: (c, speakers, n, total) {
          final s = <int>{};
          for (final x in speakers) {
            if ((x.volume ?? 0) > 20) {
              final u = x.uid ?? 0;
              s.add(u == 0 ? numId : u);
            }
          }
          if (mounted) setState(() => speaking = s);
        },
        onError: (code, msg) {
          if (mounted) setState(() => err = 'خطأ صوتي: $msg');
        },
      ));
      await e.enableAudio();
      await e.enableAudioVolumeIndication(interval: 400, smooth: 3, reportVad: true);
      await e.joinChannel(
        token: '',
        channelId: rid,
        uid: numId,
        options: const ChannelMediaOptions(
          clientRoleType: ClientRoleType.clientRoleAudience,
          channelProfile: ChannelProfileType.channelProfileLiveBroadcasting,
          autoSubscribeAudio: true,
          publishMicrophoneTrack: false,
        ),
      );
    } catch (e) {
      if (mounted) setState(() => err = 'تعذر الاتصال الصوتي، تحقق من الإنترنت و AGORA_APP_ID');
    }
  }

  Future<void> _takeSeat(int idx) async {
    if (!joined) {
      snack(context, 'الاتصال الصوتي لم يكتمل بعد');
      return;
    }
    final st = await Permission.microphone.request();
    if (!st.isGranted) {
      if (mounted) snack(context, 'صلاحية الميكروفون مطلوبة للتحدث');
      return;
    }
    try {
      await db.from('seats').delete().eq('room_id', rid).eq('user_id', uid);
      await db.from('seats').insert({
        'room_id': rid,
        'idx': idx,
        'user_id': uid,
        'name': me!['name'],
        'num_id': numId,
      });
      seatAt = DateTime.now();
      broadcaster = true;
      muted = false;
      await eng?.updateChannelMediaOptions(const ChannelMediaOptions(
        clientRoleType: ClientRoleType.clientRoleBroadcaster,
        publishMicrophoneTrack: true,
      ));
      await eng?.muteLocalAudioStream(false);
      if (mounted) setState(() {});
    } catch (e) {
      broadcaster = false;
      if (mounted) snack(context, e is PostgrestException ? 'المقعد محجوز' : errMsg(e));
    }
  }

  Future<void> _toAudience() async {
    broadcaster = false;
    muted = false;
    try {
      await eng?.updateChannelMediaOptions(const ChannelMediaOptions(
        clientRoleType: ClientRoleType.clientRoleAudience,
        publishMicrophoneTrack: false,
      ));
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _leaveSeat() async {
    try {
      await db.from('seats').delete().eq('room_id', rid).eq('user_id', uid);
    } catch (e) {
      if (mounted) snack(context, errMsg(e));
    }
    await _toAudience();
  }

  Future<void> _toggleMute() async {
    muted = !muted;
    await eng?.muteLocalAudioStream(muted);
    if (mounted) setState(() {});
  }

  Future<void> _kick(String seatId) async {
    try {
      await db.from('seats').delete().eq('id', seatId);
    } catch (e) {
      if (mounted) snack(context, errMsg(e));
    }
  }

  void _seatTap(int i, Map<String, dynamic>? s) {
    if (s == null) {
      _takeSeat(i);
      return;
    }
    final mine = s['user_id'] == uid;
    showModalBottomSheet(
      context: context,
      builder: (d) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(s['name']), subtitle: Text('المعرّف: ${s['num_id']}')),
          if (mine)
            ListTile(
                leading: Icon(muted ? Icons.mic_off : Icons.mic),
                title: Text(muted ? 'تشغيل الميكروفون' : 'كتم الميكروفون'),
                onTap: () {
                  Navigator.pop(d);
                  _toggleMute();
                }),
          if (mine)
            ListTile(
                leading: const Icon(Icons.logout),
                title: const Text('ترك المقعد'),
                onTap: () {
                  Navigator.pop(d);
                  _leaveSeat();
                }),
          if (!mine)
            ListTile(
                leading: const Icon(Icons.card_giftcard),
                title: const Text('إرسال هدية'),
                onTap: () {
                  Navigator.pop(d);
                  _giftSheet(s['user_id'], s['name']);
                }),
          if (!mine && isOwner)
            ListTile(
                leading: const Icon(Icons.person_remove),
                title: const Text('إنزال من المقعد'),
                onTap: () {
                  Navigator.pop(d);
                  _kick(s['id']);
                }),
        ]),
      ),
    );
  }

  void _giftSheet(String rcv, String rcvName) {
    if (rcv == uid) {
      snack(context, 'لا يمكنك إهداء نفسك');
      return;
    }
    showModalBottomSheet(
      context: context,
      builder: (d) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
              padding: const EdgeInsets.all(12),
              child: Text('هدية إلى $rcvName')),
          Wrap(children: [
            for (final g in gifts)
              InkWell(
                onTap: () {
                  Navigator.pop(d);
                  _sendGift(rcv, g.$1, g.$2);
                },
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(children: [
                    Text(g.$3, style: const TextStyle(fontSize: 32)),
                    Text(g.$1),
                    Text('${g.$2} 🪙'),
                  ]),
                ),
              ),
          ]),
        ]),
      ),
    );
  }

  Future<void> _sendGift(String rcv, String gift, int cost) async {
    try {
      await db.rpc('send_gift',
          params: {'p_room': rid, 'p_receiver': rcv, 'p_gift': gift, 'p_cost': cost});
    } catch (e) {
      if (mounted) snack(context, errMsg(e));
    }
  }

  Future<void> _send() async {
    final t = chat.text.trim();
    if (t.isEmpty || me == null) return;
    chat.clear();
    try {
      await db.from('messages').insert(
          {'room_id': rid, 'user_id': uid, 'name': me!['name'], 'body': t});
    } catch (e) {
      if (mounted) snack(context, errMsg(e));
    }
  }

  Future<void> _close() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('إغلاق الغرفة؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('لا')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('إغلاق')),
        ],
      ),
    );
    if (ok != true) return;
    closing = true;
    try {
      await db.from('seats').delete().eq('room_id', rid);
      await db.from('rooms').update({'active': false}).eq('id', rid);
    } catch (e) {
      closing = false;
      if (mounted) snack(context, errMsg(e));
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _leave() async {
    try {
      await db.from('seats').delete().eq('room_id', rid).eq('user_id', uid);
    } catch (_) {}
    try {
      await eng?.leaveChannel();
      await eng?.release();
    } catch (_) {}
  }

  @override
  void dispose() {
    _roomSub?.cancel();
    _leave();
    chat.dispose();
    super.dispose();
  }

  Widget _seat(int i, Map<String, dynamic>? s) {
    final taken = s != null;
    final talking = taken &&
        speaking.contains(s['num_id']) &&
        !(s['user_id'] == uid && muted);
    final nm = taken ? (s['name'] as String) : '';
    return InkWell(
      onTap: () => _seatTap(i, s),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Container(
          width: 58,
          height: 58,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: taken ? Colors.deepPurple : Colors.white10,
            border: Border.all(
                color: talking ? Colors.greenAccent : Colors.transparent, width: 3),
          ),
          child: taken
              ? Text(nm.isEmpty ? '?' : nm.characters.first,
                  style: const TextStyle(fontSize: 22))
              : const Icon(Icons.chair_alt, color: Colors.white38),
        ),
        const SizedBox(height: 4),
        Text(taken ? nm : '${i + 1}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12)),
      ]),
    );
  }

  Widget _msg(Map<String, dynamic> m) {
    final gift = m['kind'] == 'gift';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 12),
      child: gift
          ? Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                  color: const Color(0x33FFC107),
                  borderRadius: BorderRadius.circular(10)),
              child: Text('🎁 ${m['name']} ${m['body']}',
                  style: const TextStyle(color: Colors.amber)))
          : Text.rich(TextSpan(children: [
              TextSpan(
                  text: '${m['name']}: ',
                  style: TextStyle(
                      color: Colors.purpleAccent.shade100,
                      fontWeight: FontWeight.bold)),
              TextSpan(text: m['body']),
            ])),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(widget.room['title']),
          actions: [
            if (isOwner)
              IconButton(
                  icon: const Icon(Icons.power_settings_new), onPressed: _close),
          ],
        ),
        body: Column(children: [
          if (err != null)
            Container(
                width: double.infinity,
                color: Colors.red.shade900,
                padding: const EdgeInsets.all(8),
                child: Text(err!, textAlign: TextAlign.center))
          else if (!joined)
            const LinearProgressIndicator(),
          StreamBuilder<List<Map<String, dynamic>>>(
            stream: _seats,
            builder: (c, s) {
              final list = s.data ?? [];
              final byIdx = {for (final x in list) x['idx'] as int: x};
              final mine = list.any((x) => x['user_id'] == uid);
              if (!mine &&
                  broadcaster &&
                  DateTime.now().difference(seatAt).inSeconds > 4) {
                WidgetsBinding.instance
                    .addPostFrameCallback((_) => _toAudience());
              }
              return GridView.count(
                crossAxisCount: 4,
                shrinkWrap: true,
                padding: const EdgeInsets.all(8),
                physics: const NeverScrollableScrollPhysics(),
                childAspectRatio: 0.85,
                children: [for (var i = 0; i < 8; i++) _seat(i, byIdx[i])],
              );
            },
          ),
          const Divider(height: 1),
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: _msgs,
              builder: (c, s) {
                if (!s.hasData) return const Center(child: CircularProgressIndicator());
                final l = [...s.data!]..sort((a, b) =>
                    (b['created_at'] as String).compareTo(a['created_at'] as String));
                return ListView.builder(
                    reverse: true,
                    itemCount: l.length,
                    itemBuilder: (c, i) => _msg(l[i]));
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              child: Row(children: [
                if (broadcaster)
                  IconButton(
                      onPressed: _toggleMute,
                      icon: Icon(muted ? Icons.mic_off : Icons.mic,
                          color: muted ? Colors.redAccent : Colors.greenAccent)),
                Expanded(
                  child: TextField(
                    controller: chat,
                    maxLength: 300,
                    onSubmitted: (_) => _send(),
                    decoration: const InputDecoration(
                        hintText: 'اكتب رسالة...',
                        counterText: '',
                        border: OutlineInputBorder(),
                        isDense: true),
                  ),
                ),
                IconButton(onPressed: _send, icon: const Icon(Icons.send)),
                if (!isOwner)
                  IconButton(
                      onPressed: () => _giftSheet(
                          widget.room['owner'], widget.room['owner_name']),
                      icon: const Icon(Icons.card_giftcard, color: Colors.amber)),
              ]),
            ),
          ),
        ]),
      );
}
