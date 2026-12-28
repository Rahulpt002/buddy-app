// Typed protocol models. Mirrors agent/deskpanel_agent/protocol.py; both sides are
// tested against shared/fixtures/*.json.
// ignore_for_file: prefer_initializing_formals

typedef Json = Map<String, dynamic>;

double? _d(Object? v) => v == null ? null : (v as num).toDouble();
int? _i(Object? v) => v == null ? null : (v as num).toInt();
List<T> _list<T>(Object? v, T Function(Json) f) =>
    v == null ? <T>[] : (v as List).map((e) => f(e as Json)).toList(growable: false);

enum TopicStatus { ok, unconfigured, error, unsupported, starting }

TopicStatus _status(Object? s) =>
    TopicStatus.values.firstWhere((e) => e.name == s, orElse: () => TopicStatus.error);

/// Fields every topic payload carries.
abstract class TopicData {
  TopicStatus get status;
  String? get message;
}

class StatusOnly implements TopicData {
  StatusOnly(Json j)
      : status = _status(j['status']),
        message = j['message'] as String?;
  @override
  final TopicStatus status;
  @override
  final String? message;
}

// ----------------------------------------------------------------- system

class Cpu {
  Cpu(Json j)
      : pct = _d(j['pct'])!,
        model = j['model'] as String,
        cores = _i(j['cores']),
        threads = _i(j['threads']),
        tempC = _d(j['temp_c']);
  final double pct;
  final String model;
  final int? cores, threads;
  final double? tempC;
}

class Gpu {
  Gpu(Json j)
      : available = j['available'] as bool,
        pct = _d(j['pct']),
        tempC = _d(j['temp_c']),
        model = j['model'] as String?,
        vramUsed = _i(j['vram_used']),
        vramTotal = _i(j['vram_total']),
        vramLabel = (j['vram_label'] as String?) ?? 'VRAM';
  final bool available;
  final double? pct, tempC;
  final String? model;
  final int? vramUsed, vramTotal;
  final String vramLabel;
}

class SystemData implements TopicData {
  SystemData(Json j)
      : status = _status(j['status']),
        message = j['message'] as String?,
        cpu = Cpu(j['cpu'] as Json),
        gpu = Gpu(j['gpu'] as Json),
        ramUsed = _i((j['ram'] as Json)['used'])!,
        ramTotal = _i((j['ram'] as Json)['total'])!,
        diskPct = _d((j['disk'] as Json)['pct'])!,
        downBps = _d((j['net'] as Json)['down_bps'])!,
        upBps = _d((j['net'] as Json)['up_bps'])!,
        cpuHistory = ((j['history'] as Json)['cpu'] as List).map((e) => _d(e)!).toList(),
        gpuHistory = ((j['history'] as Json)['gpu'] as List).map(_d).toList(),
        downHistory = (((j['history'] as Json)['down'] as List?) ?? const []).map((e) => _d(e)!).toList(),
        upHistory = (((j['history'] as Json)['up'] as List?) ?? const []).map((e) => _d(e)!).toList();
  @override
  final TopicStatus status;
  @override
  final String? message;
  final Cpu cpu;
  final Gpu gpu;
  final int ramUsed, ramTotal;
  final double diskPct, downBps, upBps;
  final List<double> cpuHistory;
  final List<double?> gpuHistory;

  /// Throughput history, bytes/sec, oldest first (may be empty with older agents).
  final List<double> downHistory, upHistory;
}

// ----------------------------------------------------------------- network

class SpeedResult {
  SpeedResult(Json j)
      : downBps = _d(j['down_bps'])!,
        upBps = _d(j['up_bps'])!,
        pingMs = _d(j['ping_ms'])!,
        at = DateTime.fromMillisecondsSinceEpoch(_i(j['at'])!);
  final double downBps, upBps, pingMs;
  final DateTime at;
}

class SpeedProgress {
  SpeedProgress(Json j)
      : phase = j['phase'] as String,
        pct = _d(j['pct'])!,
        downBps = _d(j['down_bps']),
        upBps = _d(j['up_bps']);
  final String phase;
  final double pct;
  final double? downBps, upBps;
}

class Speedtest {
  Speedtest(Json j)
      : running = j['state'] == 'running',
        last = j['last'] == null ? null : SpeedResult(j['last'] as Json),
        progress = j['progress'] == null ? null : SpeedProgress(j['progress'] as Json);
  final bool running;
  final SpeedResult? last;
  final SpeedProgress? progress;
}

class NetworkData implements TopicData {
  NetworkData(Json j)
      : status = _status(j['status']),
        message = j['message'] as String?,
        latencyTarget = (j['latency'] as Json)['target'] as String,
        latencyMs = _d((j['latency'] as Json)['ms']),
        jitterMs = _d((j['latency'] as Json)['jitter_ms']),
        lossPct = _d((j['latency'] as Json)['loss_pct'])!,
        latencyHistory =
            (((j['latency'] as Json)['history'] as Json)['ms'] as List).map(_d).toList(),
        online = j['online'] as bool,
        onlineSince = _ts(j['online_since']),
        lastDrop = _ts(j['last_drop']),
        usageToday = _i((j['usage'] as Json)['today'])!,
        usageMonth = _i((j['usage'] as Json)['month'])!,
        speedtest = Speedtest(j['speedtest'] as Json);
  @override
  final TopicStatus status;
  @override
  final String? message;
  final String latencyTarget;
  final double? latencyMs, jitterMs;
  final double lossPct;
  final List<double?> latencyHistory;
  final bool online;
  final DateTime? onlineSince, lastDrop;
  final int usageToday, usageMonth;
  final Speedtest speedtest;
}

DateTime? _ts(Object? v) => v == null ? null : DateTime.fromMillisecondsSinceEpoch(_i(v)!);

// ----------------------------------------------------------------- claude

class LimitWindow {
  LimitWindow(Json j)
      : usedPct = _d(j['used_pct'])!,
        resetsAt = _ts(j['resets_at']),
        expired = (j['expired'] as bool?) ?? false;
  final double usedPct;
  final DateTime? resetsAt;
  final bool expired;

  /// Treat as expired client-side too once resets_at passes (data may be stale).
  bool isExpired(DateTime now) => expired || (resetsAt != null && !now.isBefore(resetsAt!));
}

class ClaudeDay {
  ClaudeDay(Json j)
      : date = DateTime.parse(j['date'] as String),
        tokens = _i(j['tokens'])!;
  final DateTime date;
  final int tokens;
}

class ModelUsage {
  ModelUsage(Json j)
      : family = j['family'] as String,
        model = j['model'] as String,
        tokens = _i(j['tokens'])!;
  final String family, model;
  final int tokens;
}

class ClaudeData implements TopicData {
  ClaudeData(Json j)
      : status = _status(j['status']),
        message = j['message'] as String?,
        fiveHour = _window(j, 'five_hour'),
        sevenDay = _window(j, 'seven_day'),
        tokens = _i((j['today'] as Json)['tokens'])!,
        outputTokens = _i((j['today'] as Json)['output_tokens'])!,
        messages = _i((j['today'] as Json)['messages'])!,
        lastHourTokens = _i((j['today'] as Json)['last_hour_tokens'])!,
        days = _list(j['days'], ClaudeDay.new),
        modelsToday = _list(j['models_today'], ModelUsage.new);
  static LimitWindow? _window(Json j, String k) {
    final l = j['limits'] as Json?;
    final w = l?[k] as Json?;
    return w == null ? null : LimitWindow(w);
  }

  @override
  final TopicStatus status;
  @override
  final String? message;
  final LimitWindow? fiveHour, sevenDay;
  final int tokens, outputTokens, messages, lastHourTokens;
  final List<ClaudeDay> days;
  final List<ModelUsage> modelsToday;
}

// ----------------------------------------------------------------- media

class MediaData implements TopicData {
  MediaData(Json j)
      : status = _status(j['status']),
        message = j['message'] as String?,
        playing = (j['playing'] as bool?) ?? false,
        source = j['source'] as String?,
        title = j['title'] as String?,
        artist = j['artist'] as String?,
        album = j['album'] as String?,
        durationMs = _i(j['duration_ms']),
        positionMs = _i(j['position_ms']),
        positionAt = _ts(j['position_at']),
        rate = _d(j['rate']) ?? 1.0,
        artId = j['art_id'] as String?,
        canSeek = ((j['can'] as Json?)?['seek'] as bool?) ?? false,
        outputName = (j['output'] as Json?)?['name'] as String?,
        outputKind = (j['output'] as Json?)?['kind'] as String?;
  @override
  final TopicStatus status;
  @override
  final String? message;
  final bool playing;
  final String? source, title, artist, album, artId;

  /// Where it's heard: the Mac's output device ("WH-1000XM6", kind bluetooth / builtin / usb /
  /// display / airplay / other), or kind "remote" when the player is silent on the Mac
  /// (Spotify Connect on a phone, AirPlay). Null from older agents.
  final String? outputName, outputKind;
  bool get playsElsewhere => outputKind == 'remote';
  final int? durationMs, positionMs;
  final DateTime? positionAt;
  final double rate;
  final bool canSeek;

  /// Interpolated playback position. [skewMs] = agent clock - phone clock.
  int positionNow(DateTime now, {int skewMs = 0}) {
    final base = positionMs ?? 0;
    if (!playing || positionAt == null) return base;
    final elapsed = now.millisecondsSinceEpoch + skewMs - positionAt!.millisecondsSinceEpoch;
    final p = base + (elapsed * rate).round();
    final d = durationMs;
    return d == null ? p : p.clamp(0, d);
  }
}

/// The music's beat, heard on the laptop (topic `media.beat`): a CoreAudio tap on the player
/// app, beat-tracked on the Mac. Beat k is at [anchorMs] + k * 60000 / [bpm] (agent clock).
/// Not [live] while nothing is heard there (paused, playing on another device, no permission).
class MediaBeat implements TopicData {
  MediaBeat(Json j)
      : status = _status(j['status']),
        message = j['message'] as String?,
        live = (j['live'] as bool?) ?? false,
        bpm = _d(j['bpm']),
        anchorMs = _i(j['anchor_ms']),
        conf = (_d(j['conf']) ?? 0).clamp(0.0, 1.0),
        level = (_d(j['level']) ?? 0).clamp(0.0, 1.0);
  @override
  final TopicStatus status;
  @override
  final String? message;
  final bool live;
  final double? bpm;
  final int? anchorMs;
  final double conf, level;

  /// Sure enough of the tempo to dance on its beats.
  bool get usable => live && conf >= .25 && anchorMs != null && bpm != null && bpm! >= 40 && bpm! <= 240;

  /// Beats since the anchor at agent time [agentMs] (fractional: the phase).
  double beatAt(int agentMs) => (agentMs - anchorMs!) * bpm! / 60000;
}

class MediaArt implements TopicData {
  MediaArt(Json j)
      : status = _status(j['status']),
        message = j['message'] as String?,
        artId = j['art_id'] as String?,
        b64 = j['b64'] as String?;
  @override
  final TopicStatus status;
  @override
  final String? message;
  final String? artId, b64;
}

// ----------------------------------------------------------------- hotspot

/// Signal grade of the roof phone (Hotspot Monitor's plan 7.1 thresholds).
enum HotspotGrade { excellent, good, fair, poor }

/// Battery temperature against the phone's own limits: warn (40 °C) / stop charging (45 °C).
enum HotspotHeat { ok, warm, hot }

class HotspotEvent {
  HotspotEvent(Json j)
      : ts = _ts(j['ts']) ?? DateTime.fromMillisecondsSinceEpoch(0),
        kind = j['kind'] as String? ?? '',
        severity = j['severity'] as String? ?? 'info',
        message = j['message'] as String? ?? '';
  final DateTime ts;
  final String kind, message;

  /// 'info' | 'warning' | 'critical'
  final String severity;
}

/// The Hotspot Monitor Overview (the roof phone sharing mobile data), via the agent.
class HotspotData implements TopicData {
  HotspotData(Json j)
      : status = _status(j['status']),
        message = j['message'] as String?,
        name = j['name'] as String?,
        model = j['model'] as String?,
        online = (j['online'] as bool?) ?? false,
        lastSeen = _ts(j['last_seen']),
        updated = _ts(j['updated']),
        internet = j['internet'] as bool?,
        downSince = _ts(j['down_since']),
        netType = j['net_type'] as String?,
        band = j['band'] as String?,
        operator = j['operator'] as String?,
        score = _d(j['score']),
        grade = HotspotGrade.values.where((g) => g.name == j['grade']).firstOrNull,
        rsrp = _d(j['rsrp']),
        sinr = _d(j['sinr']),
        rsrq = _d(j['rsrq']),
        rxBps = _d(j['rx_bps']),
        txBps = _d(j['tx_bps']),
        pingMs = _d(j['ping_ms']),
        lossPct = _d(j['loss_pct']),
        jitterMs = _d(j['jitter_ms']),
        tetherOn = j['tether_on'] as bool?,
        clients = _i(j['clients']),
        batteryPct = _d(j['battery_pct']),
        currentMa = _d(j['current_ma']),
        chargeStatus = j['charge_status'] as String?,
        plug = j['plug'] as String?,
        chargeNote = j['charge_note'] as String?,
        lowBattery = (j['low_battery'] as bool?) ?? false,
        batteryC = _d(j['battery_c']),
        cpuC = _d(j['cpu_c']),
        modemC = _d(j['modem_c']),
        thermal = j['thermal'] as String?,
        heat = HotspotHeat.values.where((h) => h.name == j['heat']).firstOrNull ?? HotspotHeat.ok,
        radioResting = (j['radio_resting'] as bool?) ?? false,
        cycleUsed = _d(j['cycle_used']),
        quota = _d(j['quota']),
        todayUsed = _d(j['today_used']),
        cycleStart = j['cycle_start'] == null ? null : DateTime.tryParse(j['cycle_start'] as String),
        uptimeS = _d(j['uptime_s']),
        agentUptimeS = _d(j['agent_uptime_s']),
        bootCount = _i(j['boot_count']),
        bootReason = j['boot_reason'] as String?,
        events = _list(j['events'], HotspotEvent.new),
        sessionExpires = _ts(j['session_expires']);
  @override
  final TopicStatus status;
  @override
  final String? message;
  final String? name, model, netType, band, operator, chargeStatus, plug, chargeNote, thermal, bootReason;

  /// Phone connected to the Hotspot Monitor Server.
  final bool online;
  final DateTime? lastSeen, updated, downSince, cycleStart, sessionExpires;

  /// Internet working on the phone (null = unknown).
  final bool? internet, tetherOn;
  final double? score, rsrp, sinr, rsrq, rxBps, txBps, pingMs, lossPct, jitterMs;
  final HotspotGrade? grade;
  final int? clients, bootCount;

  /// Battery %, net current (+ charging, - draining), temperatures in °C.
  final double? batteryPct, currentMa, batteryC, cpuC, modemC;
  final bool lowBattery, radioResting;
  final HotspotHeat heat;

  /// Bytes. [quota] is null when no data plan quota is set.
  final double? cycleUsed, quota, todayUsed;
  final double? uptimeS, agentUptimeS;

  /// Newest first (at most 8).
  final List<HotspotEvent> events;

  /// 0..1 of the data quota used, or null without a quota.
  double? get quotaFrac => quota == null || cycleUsed == null ? null : (cycleUsed! / quota!);
}

// ----------------------------------------------------------------- house

/// A battery at home. While it doesn't report, these are its last known values.
class HouseBattery {
  HouseBattery(Json j)
      : pct = _d(j['pct']),
        volts = _d(j['volts']),
        state = j['state'] as String?,
        etaMin = _i(j['eta_min']);
  final double? pct, volts;

  /// charging / battery / full / steady, or null.
  final String? state;

  /// Minutes until full (charging) or empty (on battery).
  final int? etaMin;
}

class HouseDownload {
  HouseDownload(Json j)
      : name = j['name'] as String? ?? '',
        state = j['state'] as String? ?? 'waiting',
        pct = _d(j['pct']) ?? 0,
        size = _i(j['size']) ?? 0,
        left = _i(j['left']) ?? 0,
        downBps = _d(j['down_bps']) ?? 0,
        etaS = _i(j['eta_s']);

  /// [state]: downloading / waiting / paused / checking.
  final String name, state;
  final double pct, downBps;
  final int size, left;
  final int? etaS;
  bool get running => state == 'downloading';
}

/// A phone running Homeflix. While it's offline, the rest is what it last said.
class HouseNode {
  HouseNode(Json j)
      : name = j['name'] as String? ?? 'Homeflix',
        model = j['model'] as String?,
        online = (j['online'] as bool?) ?? false,
        lastSeen = _ts(j['last_seen']),
        problem = j['problem'] as String?,
        jellyfin = j['jellyfin'] as bool?,
        downloader = j['downloader'] as bool?,
        tailscale = j['tailscale'] as bool?,
        tempC = _d(j['temp_c']),
        batteryPct = _d(j['battery_pct']),
        charging = j['charging'] as bool?,
        downBps = _d(j['down_bps']),
        upBps = _d(j['up_bps']),
        netWholePhone = j['net_of'] != 'downloads',
        storageTotal = _i(j['storage_total']),
        storageFree = _i(j['storage_free']),
        films = _i(j['films']),
        mediaBytes = _i(j['media_bytes']),
        uptimeS = _i(j['uptime_s']),
        downloads = _list(j['downloads'], HouseDownload.new);
  final String name;
  final String? model;
  final bool online;
  final DateTime? lastSeen;

  /// Why it can't be read although it answers.
  final String? problem;
  final bool? jellyfin, downloader, tailscale, charging;
  final double? tempC, batteryPct, downBps, upBps;

  /// The speed covers the phone's whole Wi-Fi; false = only its downloads.
  final bool netWholePhone;
  final int? storageTotal, storageFree, films, mediaBytes, uptimeS;

  /// Unfinished ones, the running ones first.
  final List<HouseDownload> downloads;
}

/// The House page: the router's battery, the LED bulb's battery, and Homeflix.
class HouseData implements TopicData {
  HouseData(Json j)
      : status = _status(j['status']),
        message = j['message'] as String?,
        powerSet = (j['power_set'] as bool?) ?? false,
        powerOnline = (j['power_online'] as bool?) ?? false,
        powerAt = _ts(j['power_at']),
        mains = j['mains'] as bool?,
        cutSince = _ts(j['cut_since']),
        cutsMonth = _i(j['cuts_month']),
        pack = j['pack'] == null ? null : HouseBattery(j['pack'] as Json),
        bulb = j['bulb'] == null ? null : HouseBattery(j['bulb'] as Json),
        nodes = _list(j['nodes'], HouseNode.new);
  @override
  final TopicStatus status;
  @override
  final String? message;

  /// [powerSet]: a battery page is configured; [powerOnline]: the monitor at home reports.
  final bool powerSet, powerOnline;
  final DateTime? powerAt, cutSince;

  /// Mains power at home (last known while the monitor is offline).
  final bool? mains;
  final int? cutsMonth;
  final HouseBattery? pack, bulb;

  /// As configured on the laptop, the main phone first.
  final List<HouseNode> nodes;
}

// ----------------------------------------------------------------- slack

enum SlackKind { dm, group, mention }

class SlackMsg {
  SlackMsg(Json j)
      : id = j['id'] as String,
        ts = _ts(j['ts']) ?? DateTime.fromMillisecondsSinceEpoch(0),
        channelId = j['channel_id'] as String,
        channel = j['channel'] as String,
        kind = SlackKind.values.firstWhere((k) => k.name == j['kind'], orElse: () => SlackKind.dm),
        sender = j['sender'] as String,
        senderColor = j['sender_color'] as String? ?? '#36C5F0',
        text = j['text'] as String? ?? '',
        thread = j['thread'] as bool? ?? false,
        unread = j['unread'] as bool? ?? true;
  final String id, channelId, channel, sender, senderColor, text;
  final DateTime ts;
  final SlackKind kind;
  final bool thread, unread;

  /// Initials for an avatar ("Maya Chen" -> "MC").
  String get initials {
    final parts = sender.split(RegExp(r'[\s._-]+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return (parts.length == 1 ? parts[0].substring(0, parts[0].length.clamp(0, 2)) : parts[0][0] + parts[1][0])
        .toUpperCase();
  }

  /// Where it came from, for one-line labels: "DM", "#deploys", "Priya, Leo".
  String get where => kind == SlackKind.dm ? 'DM' : channel;
}

class SlackData implements TopicData {
  SlackData(Json j)
      : status = _status(j['status']),
        message = j['message'] as String?,
        team = j['team'] as String?,
        user = j['user'] as String?,
        unread = _i(j['unread']) ?? 0,
        messages = _list(j['messages'], SlackMsg.new);
  @override
  final TopicStatus status;
  @override
  final String? message;
  final String? team, user;
  final int unread;

  /// Newest first.
  final List<SlackMsg> messages;
  List<SlackMsg> get unreadMessages => messages.where((m) => m.unread).toList();
}

// ----------------------------------------------------------------- github

class ContribDay {
  ContribDay(Json j)
      : date = DateTime.parse(j['date'] as String),
        count = _i(j['count'])!,
        level = _i(j['level'])!;
  final DateTime date;
  final int count, level;
}

class GithubData implements TopicData {
  GithubData(Json j)
      : status = _status(j['status']),
        message = j['message'] as String?,
        user = j['user'] as String?,
        total = _i((j['year'] as Json?)?['total']) ?? 0,
        commits = _i((j['year'] as Json?)?['commits']) ?? 0,
        private = _i((j['year'] as Json?)?['private']) ?? 0,
        issues = _i((j['year'] as Json?)?['issues']) ?? 0,
        weeks = (((j['year'] as Json?)?['weeks'] as List?) ?? const [])
            .map((w) => (w as List).map((d) => ContribDay(d as Json)).toList())
            .toList(),
        streakCurrent = _i((j['streak'] as Json?)?['current']) ?? 0,
        streakLongest = _i((j['streak'] as Json?)?['longest']) ?? 0,
        bestDay = ((j['streak'] as Json?)?['best_day'] as Json?) == null
            ? null
            : ContribDay({...((j['streak'] as Json)['best_day'] as Json), 'level': 4}),
        thisWeek = (((j['week'] as Json?)?['this'] as List?) ?? const []).map(_i).toList(),
        lastWeek = (((j['week'] as Json?)?['last'] as List?) ?? const []).map((e) => _i(e)!).toList(),
        weekTotal = _i((j['week'] as Json?)?['this_total']) ?? 0,
        weekDelta = _i((j['week'] as Json?)?['delta']) ?? 0,
        topRepos = _list(j['top_repos'], (r) => (name: r['name'] as String, count: _i(r['count'])!));
  @override
  final TopicStatus status;
  @override
  final String? message;
  final String? user;
  final int total, commits, private, issues;
  final List<List<ContribDay>> weeks;
  final int streakCurrent, streakLongest;
  final ContribDay? bestDay;
  final List<int?> thisWeek;
  final List<int> lastWeek;
  final int weekTotal, weekDelta;
  final List<({String name, int count})> topRepos;
}

// ----------------------------------------------------------------- shortcuts

class Tile {
  Tile(Json j)
      : id = j['id'] as String,
        label = j['label'] as String,
        icon = j['icon'] as String,
        color = j['color'] as String?,
        active = ((j['state'] as Json?)?['active'] as bool?) ?? false,
        detail = (j['state'] as Json?)?['detail'] as String?;
  final String id, label, icon;
  final String? color, detail;
  final bool active;
}

class ShortcutsData implements TopicData {
  ShortcutsData(Json j)
      : status = _status(j['status']),
        message = j['message'] as String?,
        tiles = _list(j['tiles'], Tile.new),
        volumePct = _i(j['volume_pct']);
  @override
  final TopicStatus status;
  @override
  final String? message;
  final List<Tile> tiles;
  final int? volumePct;
}

// ----------------------------------------------------------------- calendar

class CalEvent {
  CalEvent({
    required this.id,
    required this.title,
    required this.start,
    required this.end,
    this.allDay = false,
    this.location,
    this.calendar,
    this.color,
  });
  CalEvent.fromJson(Json j)
      : id = j['id'] as String,
        title = j['title'] as String,
        start = _ts(j['start'])!,
        end = _ts(j['end'])!,
        allDay = (j['all_day'] as bool?) ?? false,
        location = j['location'] as String?,
        calendar = j['calendar'] as String?,
        color = j['color'] as String?;
  final String id, title;
  final DateTime start, end;
  final bool allDay;
  final String? location, calendar, color;
}

class CalendarData implements TopicData {
  CalendarData(Json j)
      : status = _status(j['status']),
        message = j['message'] as String?,
        events = _list(j['events'], CalEvent.fromJson);
  @override
  final TopicStatus status;
  @override
  final String? message;
  final List<CalEvent> events;
}

// ----------------------------------------------------------------- zoho

/// One of my tickets (topic `zoho`). Logged minutes leave out the running timer's time.
class ZohoTicket {
  ZohoTicket(Json j)
      : id = j['id'] as String,
        key = (j['key'] as String?) ?? '#${j['id']}',
        title = j['title'] as String,
        project = j['project'] as String?,
        priority = j['priority'] as String?,
        inProgress = j['status'] == 'progress',
        statusName = j['status_name'] as String?,
        type = j['type'] as String?,
        sprint = j['sprint'] as String?,
        due = j['due'] == null ? null : DateTime.tryParse(j['due'] as String),
        estMin = _i(j['est_min']),
        loggedMin = _i(j['logged_min']) ?? 0,
        todayMin = _i(j['today_min']) ?? 0;

  /// [id] is what `zoho.start` takes; [key] is what people call it ("#4821").
  final String id, key, title;
  final String? project;

  /// high / medium / low, or null.
  final String? priority;
  final bool inProgress;

  /// What Zoho calls its status ("To do"), its kind (Story, Task, Bug) and the sprint it's in.
  final String? statusName, type, sprint;

  /// Local date, no time of day.
  final DateTime? due;
  final int? estMin;
  final int loggedMin, todayMin;
}

/// A status a ticket can be moved to (`zoho.ticket` → `statuses`), in the workflow's order.
class ZohoStatus {
  ZohoStatus(Json j)
      : id = j['id'] as String,
        name = (j['name'] as String?) ?? '',
        kind = (j['kind'] as String?) ?? 'todo';
  final String id, name;

  /// todo / progress / done.
  final String kind;
}

/// A ticket in full, read from Zoho when it's opened (the answer to `zoho.ticket`).
class ZohoTicketDetail {
  ZohoTicketDetail(Json j)
      : description = (j['description'] as String?) ?? '',
        statusId = j['status_id'] as String?,
        statuses = _list(j['statuses'], ZohoStatus.new),
        createdAt = _ts(j['created_at']),
        createdBy = j['created_by'] as String?,
        owners = ((j['owners'] as List?) ?? const []).whereType<String>().toList(growable: false),
        priority = j['priority'] as String?,
        start = j['start'] is String ? DateTime.tryParse(j['start'] as String) : null,
        due = j['due'] is String ? DateTime.tryParse(j['due'] as String) : null,
        points = _d(j['points']),
        canChange = (j['can_change'] as bool?) ?? true;
  final String description;
  final String? statusId, createdBy, priority;
  final List<ZohoStatus> statuses;
  final DateTime? createdAt, start, due;
  final List<String> owners;
  final double? points;

  /// False when the laptop keeps the phone read-only.
  final bool canChange;
}

/// The timer running (or paused) on a ticket.
class ZohoTimer {
  ZohoTimer(Json j)
      : ticketId = j['ticket_id'] as String,
        running = (j['running'] as bool?) ?? false,
        elapsedMs = _i(j['elapsed_ms']) ?? 0,
        at = _ts(j['at']);
  final String ticketId;
  final bool running;
  final int elapsedMs;
  final DateTime? at;

  /// Time on the timer now: it counts on from [at] while running. [skewMs] = agent clock -
  /// phone clock.
  int elapsedNow(DateTime now, {int skewMs = 0}) {
    if (!running || at == null) return elapsedMs;
    final since = now.millisecondsSinceEpoch + skewMs - at!.millisecondsSinceEpoch;
    return elapsedMs + (since < 0 ? 0 : since);
  }
}

class ZohoData implements TopicData {
  ZohoData(Json j)
      : status = _status(j['status']),
        message = j['message'] as String?,
        checkIn = _ts(j['check_in']),
        officeMs = _i(j['office_ms']),
        officeAt = _ts(j['office_at']),
        officeIn = (j['office_in'] as bool?) ?? true,
        targetMin = _i(j['target_min']) ?? 480,
        shiftMin = _i(j['shift_min']) ?? 540,
        breakMin = _i(j['break_min']) ?? 0,
        otherTodayMin = _i(j['other_today_min']) ?? 0,
        syncing = j['syncing'] as String?,
        syncedAt = _ts(j['synced_at']),
        timer = j['timer'] == null ? null : ZohoTimer(j['timer'] as Json),
        tickets = _list(j['tickets'], ZohoTicket.new);
  @override
  final TopicStatus status;
  @override
  final String? message;

  /// Today's attendance check-in, if there is one.
  final DateTime? checkIn;

  /// Time punched in today, from attendance: [officeMs] at [officeAt], still counting while
  /// [officeIn]. Null when the laptop only knows the check-in.
  final int? officeMs;
  final DateTime? officeAt;
  final bool officeIn;

  /// Whether there's any time in the office to show.
  bool get hasOffice => officeMs != null || checkIn != null;

  /// Minutes to log in a day, and a full day in the office.
  final int targetMin, shiftMin, breakMin;

  /// Logged today on tickets that aren't in [tickets] (ones closed since).
  final int otherTodayMin;

  /// What the laptop is reading from Zoho right now (a project's name), null when idle; and when
  /// the ticket list was last read in full.
  final String? syncing;
  final DateTime? syncedAt;
  final ZohoTimer? timer;
  final List<ZohoTicket> tickets;

  /// The ticket the timer is on.
  ZohoTicket? get current {
    final id = timer?.ticketId;
    for (final t in tickets) {
      if (t.id == id) return t;
    }
    return null;
  }

  List<ZohoTicket> get inProgress => [for (final t in tickets) if (t.inProgress) t];
  List<ZohoTicket> get todo => [for (final t in tickets) if (!t.inProgress) t];

  /// Minutes on the timer now (0 with no timer).
  double timerMin(DateTime now, {int skewMs = 0}) => (timer?.elapsedNow(now, skewMs: skewMs) ?? 0) / 60000;

  /// Minutes logged today, the running timer included.
  double loggedMin(DateTime now, {int skewMs = 0}) =>
      tickets.fold<int>(otherTodayMin, (a, t) => a + t.todayMin) + timerMin(now, skewMs: skewMs);

  /// Minutes in the office today: the punched-in time when attendance gives it (breaks left
  /// out), else the time since check-in (0 before it, or with none).
  double officeMin(DateTime now, {int skewMs = 0}) {
    final base = officeMs;
    if (base != null) {
      final at = officeAt;
      final since = officeIn && at != null ? now.millisecondsSinceEpoch + skewMs - at.millisecondsSinceEpoch : 0;
      return (base + (since < 0 ? 0 : since)) / 60000;
    }
    final c = checkIn;
    if (c == null) return 0;
    final m = (now.millisecondsSinceEpoch + skewMs - c.millisecondsSinceEpoch) / 60000;
    return m < 0 ? 0 : m;
  }
}

// ----------------------------------------------------------------- headphones

/// Sony headphones on the Mac: noise control + battery (`headphones` topic).
class HeadphonesData implements TopicData {
  HeadphonesData(Json j)
      : status = _status(j['status']),
        message = j['message'] as String?,
        connected = (j['connected'] as bool?) ?? false,
        name = j['name'] as String?,
        mode = j['mode'] as String?,
        battery = _i(j['battery']),
        charging = (j['charging'] as bool?) ?? false;
  @override
  final TopicStatus status;
  @override
  final String? message;
  final bool connected, charging;
  final String? name;

  /// 'nc' | 'ambient' | 'off' (null until read).
  final String? mode;
  final int? battery;
}

// ----------------------------------------------------------------- pet

/// The desk pet's shared state. The laptop owns it (needs drift in real time there), so
/// the phone and the desk page show the same cat; clients only send events.
class PetSettings {
  PetSettings(Json j)
      : show = (j['show'] as bool?) ?? true,
        follow = (j['follow'] as bool?) ?? true,
        climb = (j['climb'] as bool?) ?? true,
        focusNap = (j['focus_nap'] as bool?) ?? true,
        music = (j['music'] as bool?) ?? true,
        sound = (j['sound'] as bool?) ?? false,
        size = (j['size'] as String?) ?? 'm',
        activity = (j['activity'] as String?) ?? 'normal';
  final bool show, follow, climb, focusNap, music, sound;

  /// 's' | 'm' | 'l'.
  final String size;

  /// 'calm' | 'normal' | 'zoomy'.
  final String activity;
}

class PetItem {
  PetItem(Json j)
      : id = _i(j['id']) ?? 0,
        at = _i(j['at']) ?? 0,
        food = (j['food'] as String?) ?? 'kibble';
  final int id, at;

  /// Bowls: kibble | tuna | chicken.
  final String food;
}

/// Something in the cat's shop (from the laptop's tuning file; prices never live in the app).
class PetShopItem {
  PetShopItem(Json j)
      : id = (j['id'] as String?) ?? '',
        name = (j['name'] as String?) ?? '',
        price = _i(j['price']) ?? 0,
        use = (j['use'] as String?) ?? _legacyUse[j['id']],
        slot = j['slot'] as String?,
        fun = _i(j['fun']),
        xp = _i(j['xp']);
  final String id, name;
  final int price;

  /// Toys: roll | pounce | hide. Furniture: nap | scratch | sit | climb. Null for food/accessories.
  final String? use;

  /// Accessories: head | neck | face.
  final String? slot;

  /// Food: fun and bond XP when eaten.
  final int? fun, xp;

  /// Before the agent sent `use` (the first six items).
  static const _legacyUse = {'yarn': 'roll', 'mouse': 'pounce', 'box': 'hide', 'bed': 'nap', 'post': 'climb', 'perch': 'sit'};
}

class PetCatalog {
  PetCatalog(Json j)
      : food = _items(j['food']),
        toys = _items(j['toys']),
        furniture = _items(j['furniture']),
        accessories = _items(j['accessories']);
  static List<PetShopItem> _items(Object? v) => [for (final x in (v as List?) ?? const []) PetShopItem(x as Json)];
  final List<PetShopItem> food, toys, furniture, accessories;

  PetShopItem? find(String id) =>
      [...food, ...toys, ...furniture, ...accessories].where((i) => i.id == id).firstOrNull;

  /// How a toy or a piece of furniture is used (see [PetShopItem.use]).
  String? useOf(String id) => find(id)?.use ?? PetShopItem._legacyUse[id];

  bool isAccessory(String id) => accessories.any((i) => i.id == id);
}

/// A furniture item placed on one screen's page: card = the card's index in reading order.
class PetPlace {
  PetPlace(Json j)
      : item = (j['item'] as String?) ?? '',
        page = (j['page'] as String?) ?? '',
        card = _i(j['card']) ?? 0,
        fx = (_d(j['fx']) ?? .5).clamp(0.0, 1.0);
  final String item, page;
  final int card;
  final double fx;
}

/// Coins landing, a level-up, a gift... Each screen reacts once per id.
class PetEvent {
  PetEvent(Json j)
      : id = _i(j['id']) ?? 0,
        type = (j['type'] as String?) ?? 'coins',
        coins = _i(j['coins']) ?? 0,
        text = (j['text'] as String?) ?? '',
        at = _i(j['at']) ?? 0,
        level = _i(j['level']),
        unlock = j['unlock'] as String?;
  final int id, coins, at;
  final String type, text;
  final int? level;
  final String? unlock;
}

class PetStreak {
  PetStreak(Json j)
      : days = _i(j['days']) ?? 0,
        todayFed = (j['today_fed'] as bool?) ?? false,
        todayPlayed = (j['today_played'] as bool?) ?? false,
        nextDays = _i((j['next'] as Json?)?['days']),
        nextCoins = _i((j['next'] as Json?)?['coins']);
  final int days;
  final bool todayFed, todayPlayed;
  final int? nextDays, nextCoins;
}

class PetQuest {
  PetQuest(Json j)
      : id = (j['id'] as String?) ?? '',
        text = (j['text'] as String?) ?? '',
        goal = _i(j['goal']) ?? 1,
        progress = _i(j['progress']) ?? 0,
        done = (j['done'] as bool?) ?? false;
  final String id, text;
  final int goal, progress;
  final bool done;
}

class PetQuests {
  PetQuests(Json j)
      : day = (j['day'] as String?) ?? '',
        items = [for (final q in (j['items'] as List?) ?? const []) PetQuest(q as Json)],
        bonusDone = (j['bonus_done'] as bool?) ?? false,
        resetsAt = _i(j['resets_at']) ?? 0;
  final String day;
  final List<PetQuest> items;
  final bool bonusDone;
  final int resetsAt;
}

class PetLaser {
  PetLaser(Json j)
      : best = _i(j['best']) ?? 0,
        paidToday = _i(j['paid_today']) ?? 0,
        paidMax = _i(j['paid_max']) ?? 3,
        canStart = (j['can_start'] as bool?) ?? true,
        why = j['why'] as String?;
  final int best, paidToday, paidMax;
  final bool canStart;
  final String? why;
}

/// `rules.laser`: round length, reach (cat widths) and combo rules.
class PetLaserRules {
  PetLaserRules(Json j)
      : seconds = _i(j['seconds']) ?? 30,
        hitRadius = _d(j['hit_radius']) ?? .45,
        comboCards = _i(j['combo_cards']) ?? 3,
        comboMult = _i(j['combo_mult']) ?? 2;
  final int seconds, comboCards, comboMult;
  final double hitRadius;
}

class PetDiary {
  PetDiary(Json j)
      : at = DateTime.fromMillisecondsSinceEpoch(_i(j['at']) ?? 0),
        text = (j['text'] as String?) ?? '';
  final DateTime at;
  final String text;
}

class PetData implements TopicData {
  PetData(Json j)
      : status = _status(j['status']),
        message = j['message'] as String?,
        name = (j['name'] as String?) ?? '',
        settings = PetSettings((j['settings'] as Json?) ?? const {}),
        hunger = _d(j['hunger']) ?? 0,
        energy = _d(j['energy']) ?? 100,
        fun = _d(j['fun']) ?? 100,
        bond = _d(j['bond']) ?? 0,
        annoy = _d(j['annoy']) ?? 0,
        mood = (j['mood'] as String?) ?? 'content',
        asleep = (j['asleep'] as bool?) ?? false,
        happyUntil = _i(j['happy_until']) ?? 0,
        lastTouch = _i(j['last_touch']) ?? 0,
        begSince = _i(j['beg_since']) ?? 0,
        level = _i(j['level']) ?? 1,
        bondName = (j['bond_name'] as String?) ?? '',
        bowl = j['bowl'] is Map ? PetItem(j['bowl'] as Json) : null,
        treats = [for (final t in (j['treats'] as List?) ?? const []) PetItem(t as Json)],
        diary = [for (final d in (j['diary'] as List?) ?? const []) PetDiary(d as Json)],
        coins = _i(j['coins']) ?? 0,
        xp = _i(j['xp']) ?? 0,
        levelXp = _i(j['level_xp']) ?? 0,
        nextXp = _i(j['next_xp']),
        unlocked = {for (final u in (j['unlocked'] as List?) ?? const []) u as String},
        owned = {for (final o in (j['owned'] as List?) ?? const []) o as String},
        wearing = j['wearing'] as String?,
        placements = {
          for (final e in ((j['placements'] as Json?) ?? const {}).entries)
            e.key: [for (final p in (e.value as List?) ?? const []) PetPlace(p as Json)],
        },
        giftReady = j['gift_ready'] as String?,
        streak = PetStreak((j['streak'] as Json?) ?? const {}),
        quests = PetQuests((j['quests'] as Json?) ?? const {}),
        laser = PetLaser((j['laser'] as Json?) ?? const {}),
        events = [for (final e in (j['events'] as List?) ?? const []) PetEvent(e as Json)],
        catalog = PetCatalog((j['catalog'] as Json?) ?? const {}),
        unlockLevels = {
          for (final e in ((((j['rules'] as Json?) ?? const {})['unlocks'] as Json?) ?? const {}).entries)
            e.key: (e.value as num).toInt(),
        },
        laserRules = PetLaserRules(((((j['rules'] as Json?) ?? const {})['laser']) as Json?) ?? const {}),
        debug = (j['debug'] as bool?) ?? false;
  @override
  final TopicStatus status;
  @override
  final String? message;
  final String name;
  final PetSettings settings;
  final double hunger, energy, fun, bond, annoy;

  /// happy | playful | content | hungry | sleepy | sad | angry (without the phone's
  /// focus-timer override).
  final String mood;
  final bool asleep;
  final int happyUntil, lastTouch, begSince, level;
  final String bondName;
  final PetItem? bowl;
  final List<PetItem> treats;
  final List<PetDiary> diary;

  // ---- the game (coins, shop, bond levels)
  final int coins, xp, levelXp;

  /// XP this level needs in all (null at level 10).
  final int? nextXp;

  /// Unlocked bond behaviours: blink come gift music_nap highfive greet follow golden best_friends.
  final Set<String> unlocked;
  final Set<String> owned;
  final String? wearing;

  /// Furniture per screen ("phone", "desk").
  final Map<String, List<PetPlace>> placements;

  /// null | "daily" | "golden": the cat has a gift to bring.
  final String? giftReady;
  final PetStreak streak;
  final PetQuests quests;
  final PetLaser laser;

  /// Laser chase rules from the laptop's tuning file.
  final PetLaserRules laserRules;

  /// Newest last or first, ids increase; each screen handles each id once.
  final List<PetEvent> events;
  final PetCatalog catalog;

  /// Bond level each unlock arrives at.
  final Map<String, int> unlockLevels;

  /// The laptop runs in mock mode: show the Test tools.
  final bool debug;

  bool has(String unlock) => unlocked.contains(unlock);
}

// ----------------------------------------------------------------- claude.ask

/// One option of a Claude Code question (AskUserQuestion).
class ClaudeAskOption {
  ClaudeAskOption(Json j)
      : label = (j['label'] as String?) ?? '',
        description = (j['description'] as String?) ?? '';
  final String label, description;
}

class ClaudeAskQuestion {
  ClaudeAskQuestion(Json j)
      : question = (j['question'] as String?) ?? '',
        header = (j['header'] as String?) ?? '',
        multiSelect = (j['multiSelect'] as bool?) ?? false,
        options = [for (final o in (j['options'] as List?) ?? const []) if (o is Map) ClaudeAskOption(o.cast<String, dynamic>())];
  final String question, header;
  final bool multiSelect;
  final List<ClaudeAskOption> options;
}

/// Something Claude Code is waiting on: a permission prompt or a question. The laptop holds it
/// until the phone (or the desk) answers, or it expires.
class ClaudeAskItem {
  ClaudeAskItem(Json j)
      : id = (j['id'] as String?) ?? '',
        kind = (j['kind'] as String?) == 'question' ? 'question' : 'permission',
        session = (j['session'] as String?) ?? '',
        project = (j['project'] as String?) ?? '',
        tool = (j['tool'] as String?) ?? '',
        title = (j['title'] as String?) ?? '',
        summary = (j['summary'] as String?) ?? '',
        detail = (j['detail'] as String?) ?? '',
        createdAt = DateTime.fromMillisecondsSinceEpoch(_i(j['created_at']) ?? 0),
        expiresAt = DateTime.fromMillisecondsSinceEpoch(_i(j['expires_at']) ?? 0),
        questions = [
          for (final q in (j['questions'] as List?) ?? const []) if (q is Map) ClaudeAskQuestion(q.cast<String, dynamic>())
        ];

  /// 'permission' | 'question'.
  final String id, kind, session, project, tool, title, summary, detail;
  final DateTime createdAt, expiresAt;
  final List<ClaudeAskQuestion> questions;

  bool get isQuestion => kind == 'question';
}

class ClaudeAskData implements TopicData {
  ClaudeAskData(Json j)
      : status = _status(j['status']),
        message = j['message'] as String?,
        items = [
          for (final i in (j['items'] as List?) ?? const []) if (i is Map) ClaudeAskItem(i.cast<String, dynamic>())
        ].where((i) => i.id.isNotEmpty).toList();
  @override
  final TopicStatus status;
  @override
  final String? message;

  /// Oldest first (the agent sends newest last).
  final List<ClaudeAskItem> items;
}

// ----------------------------------------------------------------- registry

/// Parses a topic payload. Non-ok payloads parse to [StatusOnly] so pages can show a
/// setup/empty state without needing every field.
TopicData parseTopic(String topic, Json j) {
  final st = _status(j['status']);
  if (st != TopicStatus.ok && topic != 'media.art') return StatusOnly(j);
  return switch (topic) {
    'system' => SystemData(j),
    'network' => NetworkData(j),
    'claude' => ClaudeData(j),
    'media' => MediaData(j),
    'media.art' => MediaArt(j),
    'media.beat' => MediaBeat(j),
    'hotspot' => HotspotData(j),
    'slack' => SlackData(j),
    'github' || 'gitlab' => GithubData(j), // same shape
    'shortcuts' => ShortcutsData(j),
    'calendar' => CalendarData(j),
    'zoho' => ZohoData(j),
    'house' => HouseData(j),
    'headphones' => HeadphonesData(j),
    'pet' => PetData(j),
    'claude.ask' => ClaudeAskData(j),
    _ => StatusOnly(j),
  };
}

const allTopics = [
  'system', 'network', 'claude', 'media', 'media.art', 'hotspot', 'house', 'slack', 'github', 'gitlab', 'shortcuts',
  'calendar', 'zoho', 'headphones', 'pet', 'media.beat', 'claude.ask',
];
