import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const SmartOchkoApp());
}

class SmartOchkoApp extends StatelessWidget {
  const SmartOchkoApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Самое умное очко',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0F172A),
        cardColor: const Color(0xFF1E293B),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFF59E0B),
          secondary: Color(0xFF10B981),
        ),
      ),
      home: const HostScreen(),
    );
  }
}

class QuestionItem {
  final String id;
  final String q;
  final int a;
  QuestionItem({required this.id, required this.q, required this.a});
  Map<String, dynamic> toJson() => {'id': id, 'q': q, 'a': a};
  factory QuestionItem.fromJson(Map<String, dynamic> j) =>
      QuestionItem(id: j['id'], q: j['q'], a: j['a']);
}

final List<QuestionItem> kBuiltinQuestions = [
  QuestionItem(id: 'b1', q: 'Сколько струн у стандартной классической гитары?', a: 6),
  QuestionItem(id: 'b2', q: 'Сколько колец изображено на олимпийском флаге?', a: 5),
  QuestionItem(id: 'b3', q: 'Сколько игроков одной команды на поле в классическом футболе?', a: 11),
  QuestionItem(id: 'b4', q: 'Сколько планет в Солнечной системе на сегодняшний день?', a: 8),
  QuestionItem(id: 'b5', q: 'Сколько ног у взрослого паука?', a: 8),
  QuestionItem(id: 'b6', q: 'Сколько граней у стандартного игрального кубика?', a: 6),
  QuestionItem(id: 'b7', q: 'Сколько музыкантов в квартете?', a: 4),
  QuestionItem(id: 'b8', q: 'Сколько основных цветов в радуге принято выделять в России?', a: 7),
  QuestionItem(id: 'b9', q: 'Сколько дней в високосном феврале минус 20?', a: 9),
  QuestionItem(id: 'b10', q: 'Сколько камер в сердце человека?', a: 4),
  QuestionItem(id: 'b11', q: 'Сколько подвигов совершил Геракл минус один?', a: 11),
  QuestionItem(id: 'b12', q: 'Сколько материков на Земле по классической российской географии?', a: 6),
  QuestionItem(id: 'b13', q: 'Сколько океанов официально выделяют на Земле?', a: 5),
  QuestionItem(id: 'b14', q: 'Сколько клеток в длину имеет стандартная шахматная доска?', a: 8),
  QuestionItem(id: 'b15', q: 'Сколько игроков одной команды одновременно на площадке в баскетболе?', a: 5),
  QuestionItem(id: 'b16', q: 'Сколько игроков одной команды на поле в классическом волейболе?', a: 6),
  QuestionItem(id: 'b17', q: 'Сколько смертных грехов в христианской традиции?', a: 7),
  QuestionItem(id: 'b18', q: 'Сколько холмов, по легенде, было в Древнем Риме?', a: 7),
  QuestionItem(id: 'b19', q: 'Сколько букв в слове {БЛЭКДЖЕК}?', a: 8),
  QuestionItem(id: 'b20', q: 'Сколько часовых поясов в России?', a: 11),
  QuestionItem(id: 'b21', q: 'Сколько фильмов в основной саге «Гарри Поттер»?', a: 8),
  QuestionItem(id: 'b22', q: 'Сколько полнометражных фильмов Питер Джексон снял по книге «Властелин колец»?', a: 3),
  QuestionItem(id: 'b23', q: 'Сколько жизней по поговорке у кошки?', a: 9),
  QuestionItem(id: 'b24', q: 'Сколько нулей в одном миллиарде?', a: 9),
  QuestionItem(id: 'b25', q: 'Сколько нулей в одном миллионе?', a: 6),
];
class PlayerModel {
  String id;
  String name;
  int stack;
  int bet = 0;
  int roundContrib = 0;
  bool folded = false;
  bool stood = false;
  int openedCount = 0;
  bool actedInBet = false;
  bool answeredCurrent = false;
  List<QuestionItem> questions = [];
  Map<String, int> drafts = {};
  int realSum = 0;
  bool busted = false;
  WebSocket? socket;

  PlayerModel({required this.id, required this.name, required this.stack, this.socket});
}

class HostScreen extends StatefulWidget {
  const HostScreen({super.key});
  @override
  State<HostScreen> createState() => _HostScreenState();
}

class _HostScreenState extends State<HostScreen> {
  HttpServer? _server;
  String _serverUrl = '';
  bool _isRunning = false;
  bool _showQr = false;
  int revealedQuestions = 0;

  static const Map<String, String> phaseTitles = {
  'LOBBY': 'Ожидание игроков',
  'SHARED_1': '1-й общий вопрос',
  'SHARED_2': '2-й общий вопрос',
  'DRAW': 'Добор личных вопросов',
  'BETTING': 'Торги',
  'SHOWDOWN': 'Вскрытие',
};

  String _chipMode = 'virtual';
  int _startStack = 1000;
  int _sb = 25;
  int _sbStep = 25;
  bool _includeMath = true;

  int _roundNum = 0;
  int _dealerIdx = -1;
  String _phase = 'LOBBY';
  int _pot = 0;
  int _currentBet = 0;
  int _turnIdx = -1;
  int _firstSharedAns = 0;
  bool _potPaid = false;
  QuestionItem? _activeQuestion;
  final List<PlayerModel> _players = [];
  List<String> _winnerIds = [];

  List<QuestionItem> _customQuestions = [];
  Set<String> _usedIds = {};

  @override
  void initState() {
    super.initState();
    _loadStorage();
  }

  Future<void> _loadStorage() async {
    final prefs = await SharedPreferences.getInstance();
    final cRaw = prefs.getString('custom_q');
    if (cRaw != null) {
      final list = jsonDecode(cRaw) as List;
      _customQuestions = list.map((e) => QuestionItem.fromJson(e)).toList();
    }
    final uList = prefs.getStringList('used_q') ?? [];
    _usedIds = uList.toSet();
    setState(() {});
  }

  Future<void> _saveStorage() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('custom_q', jsonEncode(_customQuestions.map((e) => e.toJson()).toList()));
    await prefs.setStringList('used_q', _usedIds.toList());
  }

  List<QuestionItem> _generateMath() {
    final res = <QuestionItem>[];
    const words = {'БОРЩ': 4, 'ЖЮРИ': 4, 'ШПРИЦ': 5, 'ФЛАНГ': 5, 'ЙОГУРТ': 6, 'СФИНКС': 6, 'ПОЧТАМТ': 7, 'ДУРШЛАГ': 7, 'ИНЦИДЕНТ': 8, 'СЕРДЦЕЕД': 8, 'АГЕНТСТВО': 9, 'БЮЛЛЕТЕНЬ': 9, 'ЯВСТВЕННЫЙ': 10, 'КОМПРОМИСС': 10, 'АППЕНДИЦИТ': 10, 'КРИСТАЛЛЬНЫЙ': 11, 'КОММЕНТАРИЙ': 11};    words.forEach((k, v) => res.add(QuestionItem(id: 'mw_$k', q: 'Сколько букв в слове {$k}?', a: v)));
    res.add(QuestionItem(id: 'md_0', q: 'Сколько раз цифра 0 встречается в числах от 204 до 233?', a: 9));
    res.add(QuestionItem(id: 'md_1', q: 'Сколько раз цифра 1 встречается в числах от 109 до 113?', a: 10));
    res.add(QuestionItem(id: 'md_2', q: 'Сколько раз цифра 2 встречается в числах от 28 до 66?', a: 6));
    res.add(QuestionItem(id: 'md_3', q: 'Сколько раз цифра 3 встречается в числах от 2 до 35?', a: 10));
    res.add(QuestionItem(id: 'md_4', q: 'Сколько раз цифра 4 встречается в числах от 1 до 40?', a: 5));
    res.add(QuestionItem(id: 'md_5', q: 'Сколько раз цифра 5 встречается в числах от 50 до 60?', a: 11));
    res.add(QuestionItem(id: 'md_6', q: 'Сколько раз цифра 6 встречается в числах от 19 до 62?', a: 7));
    res.add(QuestionItem(id: 'md_7', q: 'Сколько раз цифра 7 встречается в числах от 25 до 73?', a: 9));
    res.add(QuestionItem(id: 'md_8', q: 'Сколько раз цифра 8 встречается в числах от 20 до 60?', a: 4));
    res.add(QuestionItem(id: 'md_9', q: 'Сколько раз цифра 9 встречается в числах от 85 до 90?', a: 2));
    return res;
  }

  List<QuestionItem> get _fullPool {
    final list = [...kBuiltinQuestions, ..._customQuestions];
    if (_includeMath) list.addAll(_generateMath());
    return list;
  }

  int get _availCount => _fullPool.where((q) => !_usedIds.contains(q.id)).length;
  Future<void> _startServer() async {
    try {
      String ip = '127.0.0.1';
      final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      for (var iface in interfaces) {
        for (var addr in iface.addresses) {
          if (!addr.isLoopback && (addr.address.startsWith('192.168.') || addr.address.startsWith('10.') || addr.address.startsWith('172.'))) {
            ip = addr.address;
            break;
          }
        }
        if (ip != '127.0.0.1') break;
      }

      int chosenPort = 8080;
      try {
        _server = await HttpServer.bind(InternetAddress.anyIPv4, 8080);
      } catch (_) {
        _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      }
      chosenPort = _server!.port;


      if (_server == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Не удалось открыть локальный порт')));
        }
        return;
      }

      _serverUrl = 'http://$ip:$chosenPort';
      _isRunning = true;
      setState(() {});

    _server!.listen((HttpRequest req) async {
      if (WebSocketTransformer.isUpgradeRequest(req)) {
        final ws = await WebSocketTransformer.upgrade(req);
        _handleSocket(ws);
      } else {
        req.response.headers.contentType = ContentType.html;
        req.response.write(_buildPlayerHtml());
        await req.response.close();
      }
    });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка запуска: $e')));
      }
    }
  }

  void _handleSocket(WebSocket ws) {
    final pid = 'p_${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(999)}';
    ws.listen((raw) {
      try {
        final msg = jsonDecode(raw.toString()) as Map<String, dynamic>;
        final type = msg['type'];
        if (type == 'JOIN') {
          final name = (msg['name'] ?? 'Игрок').toString().trim();
          final idx = _players.indexWhere((p) => p.name.toLowerCase() == name.toLowerCase());
          if (idx != -1) {
            _players[idx].socket = ws;
            _players[idx].id = pid;
          } else if (_phase == 'LOBBY' && _players.length < 15) {
            final pm = PlayerModel(id: pid, name: name, stack: _startStack, socket: ws);
            _players.add(pm);
          } else {
            ws.add(jsonEncode({
            'chipMode': _chipMode, 'sb': _sb, 'roundNum': _roundNum, 'phase': _phase,
            'phaseTitle': phaseTitles[_phase] ?? _phase, 'pot': _pot, 'currentBet': _currentBet,
            'isMyTurn': false, 'turnName': _turnIdx >= 0 ? _players[_turnIdx].name : '',
            'activeQId': null, 'myQuestions': [], 'myDrafts': {},
            'myFolded': true, 'myStack': 0, 'myBet': 0, 'isSpectator': true,
            'players': _players.map((pl) => {'id': pl.id, 'name': pl.name, 'stack': pl.stack, 'bet': pl.bet, 'folded': pl.folded, 'stood': pl.stood, 'qCount': pl.questions.length, 'openedCount': pl.openedCount, 'realSum': pl.realSum, 'busted': pl.busted}).toList(),
            'winnerIds': _winnerIds,
            }));
          return;
          }
        _broadcast();

        } else if (type == 'DRAFT') {
          final p = _players.firstWhere((e) => e.id == pid);
          p.drafts[msg['qId']] = msg['val'];
          if (_activeQuestion?.id == msg['qId']) p.answeredCurrent = true;
          _broadcast();
        } else if (type == 'ACTION') {
          _processAction(pid, msg['action'], msg['amount'] ?? 0);
        }
      } catch (_) {}
    });
  }

  QuestionItem _drawQuestion([int? maxAnswer]) {
    var pool = _fullPool;
    if (maxAnswer != null) {
      final filtered = pool.where((q) => q.a <= maxAnswer).toList();
      if (filtered.isNotEmpty) pool = filtered;
    }
    var avail = pool.where((q) => !_usedIds.contains(q.id)).toList();
    if (avail.isEmpty) avail = pool;
    final chosen = avail[Random().nextInt(avail.length)];
    _usedIds.add(chosen.id);
    _saveStorage();
    return chosen;
  }

  void _startRound() {
    if (_players.length < 2) return;
    _roundNum++;
    _dealerIdx = (_dealerIdx + 1) % _players.length;
    _pot = 0;
    _currentBet = 0;
    _potPaid = false;
    _winnerIds = [];
    for (var p in _players) {
      p.bet = 0;
      p.roundContrib = 0;
      p.folded = (_chipMode == 'virtual' && p.stack <= 0);
      p.stood = false;
      p.openedCount = 0;
      p.questions = [];
      p.drafts = {};
      p.answeredCurrent = false;
    }
    final activeCount = _players.where((p) => !p.folded).length;
    if (activeCount < 2) return;
      if (_chipMode == 'virtual') {
        if (_roundNum > 1 && (_roundNum - 1) % activeCount == 0) _sb += _sbStep;
          _dealerIdx = _findNext(_dealerIdx, (p) => !p.folded);
          final sbIdx = _findNext((_dealerIdx + 1) % _players.length, (p) => !p.folded);
          final bbIdx = _findNext((sbIdx + 1) % _players.length, (p) => !p.folded);
          _postBlind(sbIdx, _sb);
          _postBlind(bbIdx, _sb * 2);
          _currentBet = max(_players[sbIdx].bet, _players[bbIdx].bet);
          }
    final q1 = _drawQuestion();
    _firstSharedAns = q1.a;
    _activeQuestion = q1;
    _phase = 'SHARED_1';
    for (var p in _players) {
      if (!p.folded) p.questions.add(q1);
    }
    _broadcast();
  }

  void _rerollQuestion() {
    if (_activeQuestion == null) return;
    _usedIds.remove(_activeQuestion!.id);
    if (_phase == 'SHARED_1') {
      final q = _drawQuestion();
      _firstSharedAns = q.a;
      _activeQuestion = q;
      for (var p in _players) {
        p.answeredCurrent = false;
        if (!p.folded && p.questions.isNotEmpty) {
          p.drafts.remove(p.questions[0].id);
          p.questions[0] = q;
        }
      }
    } else if (_phase == 'SHARED_2') {
      final q = _drawQuestion(19 - _firstSharedAns);
      _activeQuestion = q;
      for (var p in _players) {
        p.answeredCurrent = false;
        if (!p.folded && p.questions.length >= 2) {
          p.drafts.remove(p.questions[1].id);
          p.questions[1] = q;
        }
      }
    } else if (_phase == 'DRAW' && _turnIdx >= 0) {
      final p = _players[_turnIdx];
      if (p.questions.isNotEmpty) {
        final q = _drawQuestion();
        _activeQuestion = q;
        p.answeredCurrent = false;
        p.drafts.remove(p.questions.last.id);
        p.questions[p.questions.length - 1] = q;
      }
    }
    _broadcast();
  }

  void _postBlind(int idx, int amount) {
    final p = _players[idx];
    final actual = min(p.stack, amount);
    p.stack -= actual;
    p.bet += actual;
    p.roundContrib += actual;
    _pot += actual;
  }


  int _findNext(int start, bool Function(PlayerModel) pred) {
    for (int i = 0; i < _players.length; i++) {
      final idx = (start + i) % _players.length;
      if (pred(_players[idx])) return idx;
    }
    return -1;
  }

  void _nextStep() {
    if (_phase == 'SHARED_1') {
      final q2 = _drawQuestion(19 - _firstSharedAns);
      _activeQuestion = q2;
      _phase = 'SHARED_2';
      for (var p in _players) {
        p.answeredCurrent = false;
        if (!p.folded) p.questions.add(q2);
      }
      _broadcast();
    } else if (_phase == 'SHARED_2') {
      _phase = 'DRAW';
      _activeQuestion = null;
      for (var p in _players) {
        p.answeredCurrent = false;
      }
      _turnIdx = _findNext((_dealerIdx + 2) % _players.length, (p) => !p.folded && !p.stood);
      if (_turnIdx == -1) _startBetting();
      else _broadcast();
    }
  }
  void _processAction(String pid, String action, int amount) {
    final idx = _players.indexWhere((p) => p.id == pid);
    if (idx == -1) return;
    final p = _players[idx];

    if (_phase == 'DRAW' && idx == _turnIdx) {
      if (action == 'DRAW_MORE') {
        final q = _drawQuestion();
        p.questions.add(q);
        p.answeredCurrent = false;
        _activeQuestion = q;
          _broadcast();
      } else if (action == 'STAND') {
        p.stood = true;
        _activeQuestion = null;
        final next = _findNext((idx + 1) % _players.length, (x) => !x.folded && !x.stood);
        if (next == -1) _startBetting();
        else {
          _turnIdx = next;
          _broadcast();
        }
      }
    } else if (_phase == 'BETTING') {
      if (_chipMode == 'real') {
        if (action == 'FOLD') {
          p.folded = true;
          if (_players.where((x) => !x.folded).length <= 1) _startShowdown();
          else _broadcast();
        }
        return;
      }
      if (idx != _turnIdx) return;
      if (action == 'FOLD') {
        p.folded = true;
        p.actedInBet = true;
          } else if (action == 'CALL') {
            final actual = min(p.stack, max(0, _currentBet - p.bet));
            p.stack -= actual;
            p.bet += actual;
            p.roundContrib += actual;
            _pot += actual;
            p.actedInBet = true;
          } else if (action == 'RAISE' || action == 'ALLIN') {
            int maxOpp = 0;
            for (var x in _players) {
              if (x.id != p.id && !x.folded && (x.bet + x.stack) > maxOpp) maxOpp = x.bet + x.stack;
            }
            final effectiveCap = maxOpp > 0 ? min(p.bet + p.stack, maxOpp) : (p.bet + p.stack);
            final raiseTo = action == 'ALLIN' ? effectiveCap : min(effectiveCap, max(_currentBet + _sb * 2, amount));

            final actual = min(p.stack, max(0, raiseTo - p.bet));
            p.stack -= actual;
            p.bet += actual;
            p.roundContrib += actual;
            _pot += actual;
            if (p.bet > _currentBet) {
               _currentBet = p.bet;
              for (var x in _players) {
                if (!x.folded && x.stack > 0) x.actedInBet = false;
              }
            }
            p.actedInBet = true;
          }

      final alive = _players.where((x) => !x.folded).toList();
      if (alive.length <= 1) {
        _startShowdown();
        return;
      }
      final need = alive.where((x) => x.stack > 0 && (!x.actedInBet || x.bet < _currentBet)).toList();
      if (need.isEmpty) {
        _startShowdown();
      } else {
        _turnIdx = _findNext((idx + 1) % _players.length, (x) => !x.folded && x.stack > 0 && (!x.actedInBet || x.bet < _currentBet));
        _broadcast();
      }
    }
  }

  void _startBetting() {
    _phase = 'BETTING';
    _activeQuestion = null;
    if (_players.where((x) => !x.folded).length <= 1) {
      _startShowdown();
      return;
    }
      if (_chipMode == 'virtual') {
        final withChips = _players.where((x) => !x.folded && x.stack > 0).length;
        if (withChips < 2) {
          _startShowdown();
        return;
      }
      for (var p in _players) {
        p.actedInBet = false;
      }
      _turnIdx = _findNext((_dealerIdx + 1) % _players.length, (x) => !x.folded && x.stack > 0);
      if (_turnIdx == -1) {
        _startShowdown();
      return;
      }
    } else {
      _turnIdx = -1;
    }
    _broadcast();
  }

  void _checkAndPayPot() {
    if (_potPaid) return;
    if (_players.any((x) => !x.folded && x.openedCount < x.questions.length)) return;
    _potPaid = true;
    final alive = _players.where((p) => !p.folded).toList();
    if (alive.isEmpty) return;
    List getBest(List group) {
      final typed = group.cast().toList();
      final valid = typed.where((p) => !p.busted).toList();
      if (valid.isNotEmpty) {
        int best = valid.first.realSum;
        for (var p in valid) { if (p.realSum > best) best = p.realSum; }
      return valid.where((p) => p.realSum == best).toList();
    }
    int minBust = typed.first.realSum;
    for (var p in typed) { if (p.realSum < minBust) minBust = p.realSum; }
    return typed.where((p) => p.realSum == minBust).toList();
  }
  final mainWinners = getBest(alive);
  _winnerIds = mainWinners.map((w) => w.id.toString()).toList();

if (_chipMode == 'virtual' && _pot > 0) {
final rem = <String, int>{for (var p in _players) p.id: p.roundContrib};
while (true) {
final activeContribs = rem.values.where((v) => v > 0).toList();
if (activeContribs.isEmpty) break;
final layer = activeContribs.reduce(min);
int layerPot = 0;
final contenders = [];
for (var p in _players) {
final c = rem[p.id] ?? 0;
if (c > 0) {
final take = min(c, layer);
layerPot += take;
rem[p.id] = c - take;
if (!p.folded) contenders.add(p);
}
}
final poolWinners = contenders.isNotEmpty ? getBest(contenders) : mainWinners;
final share = layerPot ~/ poolWinners.length;
int odd = layerPot % poolWinners.length;
for (var w in poolWinners) {
w.stack += share + (odd > 0 ? 1 : 0);
if (odd > 0) odd--;
}
}
}
}
void _revealNextShared() {
final target = _players.any((x) => !x.folded && x.openedCount == 0 && x.questions.isNotEmpty) ? 1 : 2;
for (var p in _players) {
if (!p.folded && p.openedCount < target && p.questions.length >= target) {
p.openedCount = target;
}
}
_checkAndPayPot();
_broadcast();
}
void _revealOne() {
for (var p in _players) {
if (!p.folded && p.openedCount < p.questions.length) {
p.openedCount++;
_checkAndPayPot();
_broadcast();
return;
}
}
}
void _revealPlayer() {
for (var p in _players) {
if (!p.folded && p.openedCount < p.questions.length) {
p.openedCount = p.questions.length;
_checkAndPayPot();
_broadcast();
return;
}
}
}
void _startShowdown() {
_phase = 'SHOWDOWN';
_activeQuestion = null;
_turnIdx = -1;
final alive = _players.where((p) => !p.folded).toList();
for (var p in alive) {
p.realSum = p.questions.fold(0, (s, q) => s + q.a);
p.busted = p.realSum > 21;
}
if (alive.length <= 1) {
for (var p in alive) {
p.openedCount = p.questions.length;
}
_checkAndPayPot();
}
_broadcast();
}

  void _broadcast() {
    setState(() {});
    for (int i = 0; i < _players.length; i++) {
      final p = _players[i];
      if (p.socket == null || p.socket!.readyState != WebSocket.open) continue;
      final safePlayers = _players.map((pl) {
        int shownSum = 0;
        for (int k = 0; k < pl.openedCount && k < pl.questions.length; k++) {
          shownSum += pl.questions[k].a;
        }
        return {'id': pl.id, 'name': pl.name, 'stack': pl.stack, 'bet': pl.bet, 'folded': pl.folded, 'stood': pl.stood, 'qCount': pl.questions.length, 'openedCount': pl.openedCount, 'realSum': shownSum, 'busted': shownSum > 21};
      }).toList();
      final myQs = List.generate(p.questions.length, (qi) {
        final q = p.questions[qi];
        final isOpen = _phase == 'SHOWDOWN' && qi < p.openedCount;
        String safeQ = q.q;
        if (!isOpen) {
          safeQ = safeQ.replaceAll(RegExp(r'\{[^}]+\}'), '«...»');
        } else {
          safeQ = safeQ.replaceAll('{', '«').replaceAll('}', '»');
        }
        return {'id': q.id, 'q': safeQ, 'a': isOpen ? q.a : null};
      });
      final allDone = _phase == 'SHOWDOWN' && _players.every((x) => x.folded || x.openedCount >= x.questions.length);
      p.socket!.add(jsonEncode({
        'chipMode': _chipMode, 'sb': _sb, 'roundNum': _roundNum, 'phase': _phase,
        'phaseTitle': phaseTitles[_phase] ?? _phase, 'pot': _pot, 'currentBet': _currentBet,
        'isMyTurn': i == _turnIdx, 'turnName': _turnIdx >= 0 ? _players[_turnIdx].name : '',
        'activeQId': _activeQuestion?.id, 'myQuestions': myQs, 'myDrafts': p.drafts,
        'myFolded': p.folded, 'myStack': p.stack, 'myBet': p.bet, 'potPaid': _potPaid,
        'players': safePlayers, 'winnerIds': allDone ? _winnerIds : [],
      }));
    }
  }

  void _openImportDialog() {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Импорт вопросов'),
        content: TextField(
          controller: ctrl,
          maxLines: 8,
          decoration: const InputDecoration(hintText: 'Вопрос | Ответ (от 1 до 11)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          ElevatedButton(
            onPressed: () {
              int added = 0;
              for (var line in ctrl.text.split('\n')) {
                final parts = line.split('|');
                if (parts.length >= 2) {
                  final q = parts[0].trim();
                  final a = int.tryParse(parts[1].trim());
                  if (q.isNotEmpty && a != null && a >= 1 && a <= 11) {
                    _customQuestions.add(QuestionItem(id: 'c_${DateTime.now().microsecondsSinceEpoch}_$added', q: q, a: a));
                    added++;
                  }
                }
              }
              _saveStorage();
              setState(() {});
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Добавлено: $added')));
            },
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Самое умное очко • Ведущий'),
        actions: [
          IconButton(icon: const Icon(Icons.upload_file), onPressed: _openImportDialog),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () async {
              _usedIds.clear();
              await _saveStorage();
              setState(() {});
            },
          ),
        ],
      ),
      body: !_isRunning ? _buildSetup() : _buildHostGame(),
    );
  }

  Widget _buildSetup() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Настройка стола', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _chipMode,
                  decoration: const InputDecoration(labelText: 'Режим фишек'),
                  items: const [
                    DropdownMenuItem(value: 'virtual', child: Text('Виртуальные фишки')),
                    DropdownMenuItem(value: 'real', child: Text('Настоящие фишки на столе')),
                  ],
                  onChanged: (v) => setState(() => _chipMode = v ?? 'virtual'),
                ),
                if (_chipMode == 'virtual') ...[
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      child: TextFormField(
                        initialValue: '$_startStack',
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Стартовый стек'),
                        onChanged: (v) => _startStack = int.tryParse(v) ?? 1000,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        initialValue: '$_sb',
                        keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Малый блайнд'),
                      onChanged: (v) => _sb = int.tryParse(v) ?? 25,
                    ),
                  ),
                ]),
                TextFormField(
                  initialValue: '$_sbStep',
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Прирост блайнда за круг'),
                  onChanged: (v) => _sbStep = int.tryParse(v) ?? 25,
                ),
              ],
                SwitchListTile(
                  title: const Text('Вопросы на логику и счёт'),
                  value: _includeMath,
                  onChanged: (v) => setState(() => _includeMath = v),
                ),
                Text('Вопросов в пуле: $_availCount из ${_fullPool.length}', style: const TextStyle(color: Colors.amber)),
                const SizedBox(height: 16),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF59E0B), foregroundColor: Colors.black, padding: const EdgeInsets.all(16)),
                  onPressed: _startServer,
                  child: const Text('ЗАПУСТИТЬ СТОЛ (WI-FI)', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
  Widget _buildHostGame() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(child: Text('Адрес: $_serverUrl', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.amber))),
                    TextButton(onPressed: () => setState(() => _showQr = !_showQr), child: Text(_showQr ? 'Скрыть QR' : 'QR-код')),
                  ],
                ),
                if (_showQr) ...[
                  const SizedBox(height: 8),
                  Container(color: Colors.white, padding: const EdgeInsets.all(8), child: QrImageView(data: _serverUrl, size: 160)),
                  const Text('Игроки сканируют QR или вводят адрес в браузере (один Wi-Fi)', style: TextStyle(fontSize: 12, color: Colors.grey)),
                ],
              ],
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Раунд $_roundNum • ${phaseTitles[_phase] ?? _phase}', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.amber)),
                    Text('Пул: $_availCount'),
                  ],
                ),
                if (_chipMode == 'virtual' && _phase != 'LOBBY')
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text('Банк: $_pot (Ставка: $_currentBet)', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.greenAccent)),
                  ),
                if (_activeQuestion != null) ...[
                  const Divider(),
                  Text(_phase == 'DRAW' ? 'Личный вопрос (${_players[_turnIdx].name}):' : 'Общий вопрос:', style: const TextStyle(color: Colors.grey)),
                  const SizedBox(height: 4),
                  Text(_activeQuestion!.q.replaceAll('{', '«').replaceAll('}', '»'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Text('Правильный ответ: ${_activeQuestion!.a}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.amber)),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.amber, side: const BorderSide(color: Colors.amber)),
                    onPressed: _rerollQuestion,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Заменить вопрос'),
                  ),
                ],
                const SizedBox(height: 12),
                if (_phase == 'LOBBY')
                ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF10B981), foregroundColor: Colors.black), onPressed: _players.length >= 2 ? _startRound : null, child: Text(_players.length >= 2 ? 'Начать 1-й раунд' : 'Нужно минимум 2 игрока', style: const TextStyle(fontWeight: FontWeight.bold))),
                if (_phase == 'SHARED_1') ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF59E0B), foregroundColor: Colors.black), onPressed: _nextStep, child: const Text('Задать 2-й общий вопрос', style: TextStyle(fontWeight: FontWeight.bold))),
                if (_phase == 'SHARED_2') ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF59E0B), foregroundColor: Colors.black), onPressed: _nextStep, child: const Text('Перейти к добору вопросов', style: TextStyle(fontWeight: FontWeight.bold))),
                if (_phase == 'DRAW') ...[
                  Text('Сейчас решает: ${_turnIdx >= 0 ? _players[_turnIdx].name : ""}', textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF3B82F6), foregroundColor: Colors.white), onPressed: _startBetting, child: const Text('Перейти к торгам', style: TextStyle(fontWeight: FontWeight.bold))),
                ],
                if (_phase == 'BETTING') ...[
                  if (_chipMode == 'virtual') Text('Ход торгов: ${_turnIdx >= 0 ? _players[_turnIdx].name : ""}', textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: Colors.green, foregroundColor: Colors.black), onPressed: _startShowdown, child: const Text('ВСКРЫТЬСЯ')),
                ],
               if (_phase == 'SHOWDOWN') ...[
                if (_players.any((x) => !x.folded && x.openedCount < x.questions.length)) ...[
                Builder(builder: (context) {
                  final np = _players.firstWhere((x) => !x.folded && x.openedCount < x.questions.length);
                  final nq = np.questions[np.openedCount];
                  final qText = nq.q.replaceAll('{', '«').replaceAll('}', '»');
                  return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                  Text('Вскрываем: ' + np.name + ' (вопрос #' + (np.openedCount + 1).toString() + ' из ' + np.questions.length.toString() + ')', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.amber, fontSize: 16)),
                  const SizedBox(height: 4),
                  Text(qText, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text('Правильный ответ: ' + nq.a.toString(), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.greenAccent)),
                  const SizedBox(height: 8),
                  ],
                );
              }),

if (_players.any((x) => !x.folded && x.openedCount < 2 && x.questions.isNotEmpty))
ElevatedButton(
style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF3B82F6), foregroundColor: Colors.white),
onPressed: _revealNextShared,
child: Text(_players.any((x) => !x.folded && x.openedCount == 0 && x.questions.isNotEmpty) ? 'Открыть 1-й общий вопрос (всем)' : 'Открыть 2-й общий вопрос (всем)', style: const TextStyle(fontWeight: FontWeight.bold)),
),
Row(children: [
Expanded(child: ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF10B981), foregroundColor: Colors.black), onPressed: _revealOne, child: const Text('1 вопрос', style: TextStyle(fontWeight: FontWeight.bold)))),
const SizedBox(width: 8),
Expanded(child: ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF06B6D4), foregroundColor: Colors.black), onPressed: _revealPlayer, child: const Text('Весь игрок', style: TextStyle(fontWeight: FontWeight.bold)))),
]),
],
if (!_players.any((x) => !x.folded && x.openedCount < x.questions.length) && _winnerIds.isNotEmpty)
Padding(
padding: const EdgeInsets.only(bottom: 8),
child: Text('Победитель раунда: ' + _players.where((x) => _winnerIds.contains(x.id)).map((x) => x.name + ' (' + x.realSum.toString() + ')').join(', '), textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Colors.greenAccent)),
),
if (!_players.any((x) => !x.folded && x.openedCount < x.questions.length) && _chipMode == 'virtual' && _players.where((x) => x.stack > 0).length < 2) ...[
Padding(
padding: const EdgeInsets.only(bottom: 8),
child: Text('Игра завершена! Победитель: ' + (_players.where((x) => x.stack > 0).isNotEmpty ? _players.firstWhere((x) => x.stack > 0).name : ''), textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.amber)),
),
ElevatedButton(
style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF10B981), foregroundColor: Colors.black),
onPressed: () {
for (var pl in _players) { pl.stack = _startStack; pl.folded = false; }
_roundNum = 0;
_phase = 'LOBBY';
_broadcast();
},
child: const Text('Заново (сбросить стеки)', style: TextStyle(fontWeight: FontWeight.bold)),
),
] else
ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF59E0B), foregroundColor: Colors.black), onPressed: _startRound, child: const Text('Следующий раунд', style: TextStyle(fontWeight: FontWeight.bold))),
                 ],
              ],
            ),
          ),
        ),
        Text('Игроки (${_players.length}/15):', style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        ..._players.asMap().entries.map((entry) {
          final idx = entry.key;
          final p = entry.value;
          final isWin = _phase == 'SHOWDOWN' && _winnerIds.contains(p.id);
          final isNextRev = _phase == 'SHOWDOWN' && !p.folded && p.questions.length > p.openedCount && _players.indexWhere((x) => !x.folded && x.questions.length > x.openedCount) == idx;
          String status = '';
          if (_chipMode == 'virtual' && p.stack <= 0 && (_phase != 'SHOWDOWN' || _potPaid)) status = 'ВЫБЫЛ';
            else if (p.folded) status = 'ПАС';

          else if (_phase == 'SHOWDOWN') {
            final allOpen = p.openedCount >= p.questions.length;
            status = allOpen ? 'Сумма: ${p.realSum}${isWin ? " 🏆" : ""}' : 'Открыто ${p.openedCount}/${p.questions.length}';
          } else {
            status = 'Ответов: ${p.drafts.length}/${p.questions.length}';
          }
          final spans = List.generate(p.questions.length, (qi) {
            final q = p.questions[qi];
            final val = p.drafts[q.id];
            final isOpen = _phase == 'SHOWDOWN' && p.openedCount > qi;
            Color c = Colors.grey;
            if (_phase != 'SHOWDOWN') c = Colors.amber;
            else if (isOpen) c = (val == q.a) ? Colors.greenAccent : Colors.redAccent;
            return TextSpan(text: '${qi > 0 ? ", " : ""}${val ?? "?"}', style: TextStyle(color: c, fontWeight: FontWeight.bold));
          });
          return Card(
            color: (idx == _turnIdx || isNextRev) ? const Color(0xFF263349) : null,
            child: ListTile(
              title: Text('${idx == _dealerIdx ? "[D] " : ""}${p.name}'),
              subtitle: Text(_chipMode == 'virtual' ? 'Стек: ${p.stack}\nСтавка: ${p.bet}' : 'Вопросов: ${p.questions.length}'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(status, style: TextStyle(fontWeight: FontWeight.bold, color: p.folded ? Colors.red : Colors.amber)),
                      RichText(text: TextSpan(children: spans)),
                      Text('Сумма цифр: ${p.drafts.values.fold(0, (a, b) => a + b)}', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                    ],
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.redAccent, size: 20),
                    onPressed: () => showDialog(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: Text('Удалить ${p.name}?'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Нет')),
                          TextButton(
                            onPressed: () { _players.removeAt(idx); _broadcast(); Navigator.pop(c); },
                            child: const Text('Удалить', style: TextStyle(color: Colors.red)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
  String _buildPlayerHtml() {
    final l = String.fromCharCode(60);
    final g = String.fromCharCode(62);
    return '''
${l}!DOCTYPE html${g}${l}html lang="ru"${g}${l}head${g}${l}meta charset="UTF-8"${g}
${l}meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no"${g}
${l}title${g}Самое умное очко${l}/title${g}
${l}style${g}
body{margin:0;padding:14px;font-family:sans-serif;background:#0f172a;color:#f8fafc}
.card{background:#1e293b;border-radius:14px;padding:14px;margin-bottom:12px}
.btn{display:block;width:100%;padding:14px;border:none;border-radius:10px;font-size:16px;font-weight:700;cursor:pointer;margin-bottom:8px;color:#fff;background:#3b82f6}
.acc{background:#f59e0b;color:#0f172a}.grn{background:#10b981;color:#0f172a}.red{background:#ef4444}
input{width:100%;box-sizing:border-box;padding:12px;border-radius:10px;border:1px solid #334155;background:#0f172a;color:#fff;font-size:16px;margin-bottom:10px}
.grid{display:grid;grid-template-columns:repeat(4,1fr);gap:8px}
.nb{padding:14px 0;font-size:18px;font-weight:800;border-radius:10px;border:2px solid #334155;background:#0f172a;color:#fff}
.nb.sel{background:#f59e0b;color:#0f172a;border-color:#f59e0b}
.hide{display:none!important}
.q{background:#0f172a;padding:10px;border-radius:10px;margin-bottom:8px}
.row{display:flex;gap:8px}.row>*{flex:1}
${l}/style${g}${l}/head${g}${l}body${g}
${l}div id="login" class="card"${g}${l}h2${g}Вход за стол${l}/h2${g}${l}input id="nm" placeholder="Твоё имя" maxlength="16"${g}${l}button class="btn grn" onclick="go()"${g}Войти${l}/button${g}${l}/div${g}
${l}div id="game" class="hide"${g}
${l}div class="card" style="display:flex;justify-content:space-between"${g}${l}b id="pName"${g}${l}/b${g}${l}b id="pStack" style="color:#f59e0b"${g}${l}/b${g}${l}/div${g}
${l}div id="pot" class="card hide" style="background:#f59e0b;color:#0f172a;font-weight:800;text-align:center"${g}${l}/div${g}
${l}div class="card" style="text-align:center;font-weight:700;color:#f59e0b" id="st"${g}${l}/div${g}
${l}div id="padCard" class="card hide"${g}${l}div style="margin-bottom:8px;font-weight:700"${g}Твой тайный ответ (1-11):${l}/div${g}${l}div class="grid" id="pad"${g}${l}/div${g}${l}/div${g}
${l}div id="drawCard" class="card hide"${g}${l}div style="margin-bottom:8px;font-weight:700"${g}Добор вопросов:${l}/div${g}${l}div class="row"${g}${l}button class="btn acc" onclick="act('DRAW_MORE')"${g}+ Ещё${l}/button${g}${l}button class="btn grn" onclick="act('STAND')"${g}Хватит${l}/button${g}${l}/div${g}${l}/div${g}
${l}div id="betCard" class="card hide"${g}
${l}div id="vBet"${g}${l}div class="row"${g}${l}button class="btn red" onclick="act('FOLD')"${g}Фолд${l}/button${g}${l}button class="btn grn" id="callBtn" onclick="act('CALL')"${g}Колл${l}/button${g}${l}/div${g}
${l}div id="rRow" class="row" style="margin-bottom:8px"${g}${l}input id="rInp" type="number" style="margin:0"${g}${l}button class="btn acc" style="margin:0" onclick="act('RAISE',+document.getElementById('rInp').value)"${g}Рейз${l}/button${g}${l}/div${g}
${l}button class="btn acc" style="background:#f97316;color:#fff" id="allInBtn" onclick="act('ALLIN')"${g}Ва-банк (All-in)${l}/button${g}${l}/div${g}
${l}div id="rBet" class="hide"${g}${l}button class="btn red" onclick="act('FOLD')"${g}Я спасовал${l}/button${g}${l}/div${g}
${l}/div${g}
${l}div id="qCard" class="card hide"${g}${l}div style="margin-bottom:8px;font-weight:700"${g}Мои вопросы (черновик: ${l}span id="dSum"${g}0${l}/span${g}):${l}/div${g}${l}div id="qList"${g}${l}/div${g}${l}/div${g}
${l}div id="sdCard" class="card hide"${g}${l}div style="margin-bottom:8px;font-weight:700;color:#f59e0b"${g}Итоги вскрытия:${l}/div${g}${l}div id="sdList"${g}${l}/div${g}${l}/div${g}
${l}/div${g}
${l}script${g}
let ws;
function joinWs(n){localStorage.setItem('ochko_name',n);ws=new WebSocket('ws://'+location.host+'/ws');ws.onopen=()=>{ws.send(JSON.stringify({type:'JOIN',name:n}));document.getElementById('login').classList.add('hide');document.getElementById('game').classList.remove('hide');document.getElementById('pName').innerHTML=n+' <span style="font-size:12px;color:#94a3b8;text-decoration:underline;cursor:pointer" onclick="exitRoom()">[Выйти]</span>';};ws.onmessage=e=>render(JSON.parse(e.data));ws.onclose=()=>{setTimeout(()=>{if(localStorage.getItem('ochko_name'))joinWs(n);},2000);};}
function go(){const n=document.getElementById('nm').value.trim();if(n)joinWs(n);}
function exitRoom(){localStorage.removeItem('ochko_name');location.reload();}
window.addEventListener('load',()=>{const saved=localStorage.getItem('ochko_name');if(saved)joinWs(saved);});function ans(qId,v){ws.send(JSON.stringify({type:'DRAFT',qId:qId,val:v}));}
function act(a,m){ws.send(JSON.stringify({type:'ACTION',action:a,amount:m||0}));}
let selQ=null,lastQ=null;
function setPad(id,s){
const pc=document.getElementById('padCard'),pad=document.getElementById('pad');
if(!id||s.myFolded||s.phase=='SHOWDOWN'){pc.classList.add('hide');return;}
pc.classList.remove('hide');pad.innerHTML='';
for(let n=1;n<=11;n++){const b=document.createElement('button');b.className='nb'+(s.myDrafts[id]==n?' sel':'');b.textContent=n;b.onclick=function(){selQ=id;ans(id,n);};pad.appendChild(b);}
}
function render(s){
document.getElementById('pStack').textContent=s.chipMode=='virtual'?('Стек: '+s.myStack):'';
const pot=document.getElementById('pot');
if(s.chipMode=='virtual'&&s.phase!='LOBBY'){pot.classList.remove('hide');pot.textContent='Банк: '+s.pot+' | Ставка: '+s.currentBet;}else pot.classList.add('hide');
const isLost=s.chipMode=='virtual'&&s.myStack<=0&&((s.phase=='SHOWDOWN'&&s.potPaid)||s.phase=='LOBBY'||(s.myFolded&&s.roundNum>0))&&!s.isSpectator;
const stEl=document.getElementById('st');
stEl.style.color=isLost?'#ef4444':'#f59e0b';
stEl.textContent=s.isSpectator?'Режим зрителя':(isLost?'ВЫ ПРОИГРАЛИ (фишки закончились)':(s.myFolded?'Вы спасовали':(s.phase=='LOBBY'?'Ожидание игроков...':(s.isMyTurn?'ВАШ ХОД!':(s.phaseTitle||s.phase)))));
if(s.activeQId&&s.activeQId!==lastQ){lastQ=s.activeQId;selQ=s.activeQId;}
const qc=document.getElementById('qCard'),ql=document.getElementById('qList');
if(s.myQuestions.length){
qc.classList.remove('hide');ql.innerHTML='';let ds=0;
s.myQuestions.forEach((q,i)=>{
  const v=s.myDrafts[q.id];
  if(v)ds+=v;
  const isSel=(selQ||s.activeQId)==q.id&&s.phase!='SHOWDOWN'&&!s.myFolded;
  const d=document.createElement('div');
  d.className='q';
  d.style.cursor='pointer';
  d.style.border=isSel?'2px solid #f59e0b':'2px solid transparent';
  d.onclick=()=>{selQ=q.id;render(s);};
  const t1=document.createElement('div');
  t1.textContent='#'+(i+1)+': '+q.q+(isSel?' [Редактируется]':'');
  const t2=document.createElement('div');
  t2.style.marginTop='4px';
  t2.style.fontWeight='bold';
  t2.textContent='Мой ответ: '+(v||'-');
  if(q.a!=null){
    t2.style.color=(v==q.a)?'#10b981':'#ef4444';
    t2.textContent+=(v==q.a)?' ✔':' ✘';
    const t3=document.createElement('div');
    t3.style.color='#f59e0b';
    t3.style.fontWeight='bold';
    t3.textContent='Верный ответ: '+q.a;
    d.append(t1,t2,t3);
  }else{
    t2.style.color='#94a3b8';
    d.append(t1,t2);
  }
  ql.appendChild(d);
});
document.getElementById('dSum').textContent=ds;
}else qc.classList.add('hide');
setPad(selQ||s.activeQId,s);document.getElementById('drawCard').classList.toggle('hide',!(!s.myFolded&&s.phase=='DRAW'&&s.isMyTurn&&!(s.activeQId&&!s.myDrafts[s.activeQId])));
const bc=document.getElementById('betCard');
if(!s.myFolded&&s.phase=='BETTING'){bc.classList.remove('hide');document.getElementById('vBet').classList.toggle('hide',s.chipMode!='virtual'||!s.isMyTurn);document.getElementById('rBet').classList.toggle('hide',s.chipMode=='virtual');
if(s.chipMode=='virtual'&&s.isMyTurn){const tc=Math.max(0,s.currentBet-s.myBet);const canRaise=(s.myStack+s.myBet)>s.currentBet;document.getElementById('callBtn').textContent=tc>=s.myStack?('Колл / Ва-банк ('+s.myStack+')'):(tc?('Колл ('+tc+')'):'Чек');let maxOpp=0;s.players.forEach(p=>{if(!p.folded&&p.name!==localStorage.getItem('ochko_name')&&(p.bet+p.stack)>maxOpp)maxOpp=p.bet+p.stack;});
const effMax=maxOpp>0?Math.min(s.myStack+s.myBet,maxOpp):(s.myStack+s.myBet);
const realCanRaise=effMax>s.currentBet;
document.getElementById('rRow').classList.toggle('hide',!realCanRaise);document.getElementById('allInBtn').classList.toggle('hide',tc>=s.myStack||!realCanRaise);document.getElementById('allInBtn').textContent='Ва-банк ('+(effMax-s.myBet)+')';document.getElementById('rInp').value=Math.min(effMax,s.currentBet+s.sb*2);}}else bc.classList.add('hide');
const sc=document.getElementById('sdCard'),sl=document.getElementById('sdList');
if(s.phase=='SHOWDOWN'){
  sc.classList.remove('hide');sl.innerHTML='';
  const ws=s.players.filter(p=>s.winnerIds.includes(p.id));
  if(ws.length){const w=document.createElement('div');w.className='q';w.style.border='2px solid #f59e0b';w.style.color='#f59e0b';w.style.fontWeight='bold';w.textContent='Победитель: '+ws.map(x=>x.name+' ('+x.realSum+')').join(', ');sl.appendChild(w);}
  s.players.forEach(p=>{const d=document.createElement('div');d.className='q';let st='';if(p.folded)st='ПАС';else if(p.openedCount>=p.qCount)st=p.realSum==21?(p.realSum+' — ОЧКО!'):(p.realSum>21?(p.realSum+' — ПЕРЕБОР'):(p.realSum+' очков'));else st=p.realSum+' очков ('+p.openedCount+'/'+p.qCount+')';d.textContent=p.name+': '+st;sl.appendChild(d);});
}else sc.classList.add('hide');
}
${l}/script${g}${l}/body${g}${l}/html${g}''';
  }
}
