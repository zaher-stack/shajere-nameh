import 'channels.dart';
import 'chat.dart';

class Election {
  String id;
  String channelId;
  String title;
  List<String> candidateIds;
  Map<String, String> votes; // voter -> candidate (آخرین رأی ملاک)
  int deadline;
  String status; // open | closed
  String createdBy;
  int t;

  Election({
    required this.id,
    required this.channelId,
    required this.title,
    List<String>? candidateIds,
    Map<String, String>? votes,
    this.deadline = 0,
    this.status = 'open',
    this.createdBy = '',
    this.t = 0,
  })  : candidateIds = candidateIds ?? [],
        votes = votes ?? {};

  Map<String, dynamic> toJson() => {
        'id': id,
        'ch': channelId,
        'title': title,
        'cands': candidateIds,
        'votes': votes,
        'dl': deadline,
        'st': status,
        'by': createdBy,
        't': t,
      };

  static Election fromJson(Map<String, dynamic> j) => Election(
        id: '${j['id'] ?? ''}',
        channelId: '${j['ch'] ?? ''}',
        title: '${j['title'] ?? ''}',
        candidateIds:
            List<String>.from((j['cands'] as List?)?.map((e) => '$e') ?? []),
        votes: Map<String, String>.from(
            (j['votes'] as Map?)?.map((k, v) => MapEntry('$k', '$v')) ?? {}),
        deadline: ((j['dl'] ?? 0) as num).toInt(),
        status: '${j['st'] ?? 'open'}',
        createdBy: '${j['by'] ?? ''}',
        t: ((j['t'] ?? 0) as num).toInt(),
      );

  Map<String, int> tally() {
    final out = <String, int>{};
    for (final c in votes.values) {
      out[c] = (out[c] ?? 0) + 1;
    }
    return out;
  }

  String? winner() {
    final t = tally();
    String? best;
    var bestN = 0;
    for (final e in t.entries) {
      if (e.value > bestN) {
        bestN = e.value;
        best = e.key;
      }
    }
    return best;
  }
}

class VotingRegistry {
  static List<Election> elections = [];

  static Future<void> load() async {
    final list = await ChatService.syncLatest('votes', 'votes_cache', 'id');
    elections = list
        .where((m) => '${m['ty'] ?? ''}' == 'election')
        .map(Election.fromJson)
        .toList();
  }

  static Future<bool> save(Election e) async {
    e.t = DateTime.now().millisecondsSinceEpoch;
    final ok = await ChatService.post('votes', {'ty': 'election', ...e.toJson()});
    if (ok) {
      elections.removeWhere((x) => x.id == e.id);
      elections.add(e);
    }
    return ok;
  }

  static Future<bool> vote(Election e, String voter, String candidate) async {
    if (e.status != 'open') return false;
    if (e.deadline > 0 &&
        DateTime.now().millisecondsSinceEpoch > e.deadline) {
      return false;
    }
    if (!e.candidateIds.contains(candidate)) return false;
    e.votes[voter] = candidate;
    return save(e);
  }

  /// بستن رأی‌گیری و تعیین خودکار شورا
  static Future<bool> close(Election e) async {
    if (e.status == 'closed') return true;
    e.status = 'closed';
    final w = e.winner();
    if (w != null) {
      final ch = ChannelRegistry.byId(e.channelId);
      if (ch != null && ch.councilId != w) {
        ch.councilId = w;
        await ChannelRegistry.save(ch);
      }
    }
    return save(e);
  }

  static Future<void> autoCloseDue() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final e in elections) {
      if (e.status == 'open' && e.deadline > 0 && now > e.deadline) {
        await close(e);
      }
    }
  }

  static List<Election> forChannel(String channelId) =>
      elections.where((e) => e.channelId == channelId).toList()
        ..sort((a, b) => b.t.compareTo(a.t));
}
