/// The client of the online service: requests, answers and what went wrong, in words.
///
/// The types are those of `rust/api`, written again in Dart; `test/online/story_test.dart` holds
/// them to what the real service answers.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show Place;
import 'package:fit_app/ui/format.dart';

typedef Answer = ({int status, String body});

/// Sends one request. Throws an [IOException] when the service cannot be reached.
typedef Send = Future<Answer> Function(String method, Uri url, Map<String, String> headers, String? body);

/// The address the app may talk to, or null: https, and in debug builds also this computer (and the
/// computer as an emulator sees it) over http.
Uri? serviceAddress(String text, {required bool debug}) {
  final url = Uri.tryParse(text);
  if (url == null || url.host.isEmpty) return null;
  final local = const {'localhost', '127.0.0.1', '10.0.2.2'}.contains(url.host);
  return url.isScheme('https') || (debug && local && url.isScheme('http')) ? url : null;
}

/// Larger than any answer of the service.
const _largest = 4 * 1024 * 1024;

Send _overHttp() {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  return (method, url, headers, body) async {
    final request = await client.openUrl(method, url);
    // A redirect would take the session token somewhere else.
    request.followRedirects = false;
    headers.forEach(request.headers.set);
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(body));
    }
    final response = await request.close();
    final bytes = BytesBuilder(copy: false);
    await for (final part in response) {
      bytes.add(part);
      if (bytes.length > _largest) throw const HttpException('The answer is too large');
    }
    return (status: response.statusCode, body: utf8.decode(bytes.takeBytes(), allowMalformed: true));
  };
}

/// Why a request did not work. [code] is the service's, or `offline`, `timeout` or `bad_answer`.
class Problem implements Plain {
  Problem(this.code, {this.message, this.retryAt});
  final String code;

  /// The service's own words.
  final String? message;

  /// With `daily_limit`, when the next day starts.
  final DateTime? retryAt;

  /// Whether the same request may work later.
  bool get waits =>
      const {'offline', 'timeout', 'bad_answer', 'rate_limited', 'daily_limit', 'internal'}.contains(code);

  @override
  String get sentence => say(DateTime.now());

  /// [sentence] as said at [now].
  String say(DateTime now) => switch (code) {
    'offline' => 'You are not connected to the internet.',
    'timeout' => 'The service took too long to answer.',
    'bad_answer' || 'internal' => 'Something went wrong at our end. Try again later.',
    'bad_request' || 'bad_plan' => _sentence(message ?? 'That could not be accepted'),
    'too_large' => 'That is too large to send.',
    'bad_token' => 'Signing in with Google did not work. Try again.',
    'signed_out' => 'You are signed out. Sign in again.',
    'birth_date_needed' => 'Your month and year of birth are needed for a new account.',
    'too_young' => 'Brawno is for 16 and over.',
    'barred' => 'This Google account cannot be used for a Brawno account.',
    'adults_only' => 'This needs you to be 18 or older.',
    'forbidden' => 'You are not allowed to do that.',
    'not_found' => 'It is not there any more.',
    'handle_taken' => 'That username is taken. Try another.',
    'name_needed' => 'Add your name to your profile first.',
    'changed' => 'It was changed meanwhile.',
    'write_id_needed' || 'write_id_reused' => 'That change could not be sent. Make it again.',
    'too_many' => _sentence(message ?? 'You have reached the most one account may have'),
    'rate_limited' => 'Too many requests at once. Wait a minute and try again.',
    'daily_limit' => "You have reached today's limit.${_after(now)}",
    _ => 'The service could not do that. Update the app and try again.',
  };

  String _after(DateTime now) {
    final at = retryAt?.toLocal();
    if (at == null) return ' Try again tomorrow.';
    String two(int n) => '$n'.padLeft(2, '0');
    final later = at.day == now.day ? '' : ' tomorrow';
    return ' Try again after ${two(at.hour)}:${two(at.minute)}$later.';
  }

  static String _sentence(String text) => text.endsWith('.') ? text : '$text.';

  @override
  String toString() => 'Problem($code)';
}

/// Someone, as lists show them.
class Person {
  const Person({required this.id, required this.handle, required this.name, this.avatar = '', this.week});
  Person.fromJson(Map<String, dynamic> json)
    : this(
        id: json['id'] as String,
        handle: json['handle'] as String?,
        name: json['name'] as String,
        avatar: json['avatar'] as String? ?? '',
        week: json['week'] as Map<String, dynamic>?,
      );
  final String id, name;

  /// In the list of friends alone: the week they show to friends.
  final Map<String, dynamic>? week;

  Map<String, dynamic> get json => {'id': id, 'handle': handle, 'name': name, 'avatar': avatar, 'week': ?week};

  /// The letters of the avatar, or empty.
  final String avatar;
  final String? handle;
}

class Profile {
  const Profile({
    required this.id,
    this.handle,
    this.name = '',
    this.line = '',
    this.town = '',
    this.links = const [],
    this.follows = false,
    this.followsMe = false,
    this.avatar = '',
    this.year,
    this.lift,
    this.week,
    this.json = const {},
  });
  Profile.fromJson(Map<String, dynamic> json)
    : this(
        id: json['id'] as String,
        handle: json['handle'] as String?,
        name: json['name'] as String,
        line: json['line'] as String,
        town: json['town'] as String,
        links: [for (final link in json['links'] as List) (link as Map)['url'] as String],
        follows: json['follows'] as bool? ?? false,
        avatar: json['avatar'] as String? ?? '',
        followsMe: json['follows_me'] as bool? ?? false,
        year: json['year'] as Map<String, dynamic>?,
        lift: json['lift'] as Map<String, dynamic>?,
        week: json['week'] as Map<String, dynamic>?,
        json: json,
      );
  final String id, name, line, town;

  /// Whether this one follows the account asking. With [follows], they are friends.
  final bool followsMe;

  /// The graphs the account asking may see: each as the service holds it.
  final Map<String, dynamic>? year, lift, week;

  /// As the service sent it, to be kept for without internet.
  final Map<String, dynamic> json;

  /// The letters of the avatar, or empty.
  final String avatar;
  final String? handle;
  final List<String> links;

  /// Whether the account asking follows this one.
  final bool follows;
}

/// Your own account.
class Me {
  const Me({required this.profile, required this.adult});
  Me.fromJson(Map<String, dynamic> json) : this(profile: Profile.fromJson(json), adult: json['adult'] as bool);
  final Profile profile;

  /// Under 18, the profile is seen by nobody else.
  final bool adult;
}

enum PlanStatus { waiting, listed, hidden, rejected }

/// What a list shows of a published plan.
class Published {
  const Published({
    required this.id,
    required this.title,
    required this.about,
    required this.place,
    required this.days,
    required this.uses,
    required this.version,
    required this.status,
    required this.author,
    required this.week,
    required this.routines,
    required this.own,
    this.around = const [],
  });

  factory Published.fromJson(Map<String, dynamic> json) {
    final card = json['card'] as Map<String, dynamic>? ?? const {};
    return Published(
      id: json['id'] as String,
      title: json['title'] as String,
      about: json['about'] as String,
      place: Place.values.byName(json['place'] as String),
      days: json['days'] as int,
      uses: json['uses'] as int,
      version: json['version'] as int,
      status: PlanStatus.values.byName(json['status'] as String),
      author: Person.fromJson(json['author'] as Map<String, dynamic>),
      week: [for (final day in card['week'] as List? ?? const []) day as int?],
      routines: [
        for (final routine in card['routines'] as List? ?? const [])
          [for (final e in routine as List) (id: (e as List)[0] as String, work: e[1] as int, rest: e[2] as int)],
      ],
      around: [for (final r in card['around'] as List? ?? const []) ((r as List)[0] as int, r[1] as int)],
      own: {
        for (final MapEntry(:key, :value) in (card['own'] as Map? ?? const {}).entries) key as String: value as String,
      },
    );
  }

  final String id, title, about;
  final Place place;
  final int days, uses, version;
  final PlanStatus status;
  final Person author;

  /// Monday first: that day's routine, or null for rest.
  final List<int?> week;

  /// Each exercise: its id and the seconds its sets work and rest.
  final List<List<({String id, int work, int rest})>> routines;

  /// The main muscle of each exercise the author made.
  final Map<String, String> own;

  /// How many of each routine's exercises are warm-up, at its start, and stretch, at its end. Empty
  /// where none are.
  final List<(int, int)> around;
}

typedef Paged<T> = ({List<T> items, String? next});

class Api {
  Api(this.base, {required this.token, Send? send, this.timeout = const Duration(seconds: 15), this.heardMe})
    : _send = send ?? _overHttp();

  /// Told of every answer about the account, with the token it was asked with.
  final Future<void> Function(String token, Map<String, dynamic> me)? heardMe;

  final Uri base;

  /// The session's token, when signed in.
  final String? Function() token;
  final Send _send;
  final Duration timeout;

  Api withTimeout(Duration time) => Api(base, token: token, send: _send, timeout: time, heardMe: heardMe);

  /// The same service, asked with [fixed] whoever is signed in by then.
  Api as(String? fixed) => Api(base, token: () => fixed, send: _send, timeout: timeout, heardMe: heardMe);

  Future<Map<String, dynamic>> _call(
    String method,
    String path, {
    Map<String, String?> query = const {},
    Object? body,
    String? writeId,
  }) async {
    final asked = {for (final MapEntry(:key, :value) in query.entries) key: ?value};
    // A queued change carries its query in the path: a "?" left there would be sent as %3F.
    final [route, ...rest] = path.split('?');
    if (rest.isNotEmpty) asked.addAll(Uri.splitQueryString(rest.join('?')));
    final url = base.replace(path: route, queryParameters: asked.isEmpty ? null : asked);
    final signed = token();
    final Answer answer;
    try {
      answer = await _send(method, url, {
        'Accept': 'application/json',
        if (signed != null) 'Authorization': 'Bearer $signed',
        'Write-Id': ?writeId,
      }, body == null ? null : (body is String ? body : jsonEncode(body))).timeout(timeout);
    } on TimeoutException {
      throw Problem('timeout');
    } on IOException {
      throw Problem('offline');
    }
    try {
      final json = answer.body.isEmpty ? null : jsonDecode(answer.body);
      if (answer.status >= 200 && answer.status < 300) {
        final given = json is List ? {'items': json} : json as Map<String, dynamic>? ?? const <String, dynamic>{};
        if (method == 'GET' && path == '/v1/me' && signed != null) await heardMe?.call(signed, given);
        return given;
      }
      final error = (json as Map)['error'] as Map;
      final retry = error['retry_at'] as int?;
      throw Problem(
        error['code'] as String,
        message: error['message'] as String?,
        retryAt: retry == null ? null : DateTime.fromMillisecondsSinceEpoch(retry),
      );
    } on Problem {
      rethrow;
    } on Object {
      if (answer.status == 429) throw _turnedAway(answer.body);
      throw Problem('bad_answer');
    }
  }

  /// A 429 that is not the service's own is Cloudflare's. Its error 1027 says the day's requests are
  /// used up: they start again at midnight UTC, and asking before that is in vain.
  static Problem _turnedAway(String page) {
    if (!page.contains('1027')) return Problem('rate_limited');
    const day = Duration.millisecondsPerDay;
    final next = (DateTime.now().millisecondsSinceEpoch ~/ day + 1) * day;
    return Problem('daily_limit', retryAt: DateTime.fromMillisecondsSinceEpoch(next));
  }

  /// Any request, for the parts that keep their own. The answer is read by whoever asked; lists and
  /// nothing come as an empty map.
  Future<Map<String, dynamic>> request(
    String method,
    String path, {
    Object? body,
    String? writeId,
    Map<String, String?> query = const {},
  }) => _call(method, path, body: body, writeId: writeId, query: query);

  /// A change. [writeId] is left out only for signing out and deleting the account.
  Future<Map<String, dynamic>> write(String method, String path, {Object? body, String? writeId}) =>
      _call(method, path, body: body, writeId: writeId);

  /// An answer that is not as expected is the service's fault, like any other.
  static T _read<T>(T Function() read) {
    try {
      return read();
    } on Object {
      throw Problem('bad_answer');
    }
  }

  /// Null for one that cannot be read, say from a newer service: the others are still good.
  static T? _entry<T>(Object? json, T Function(Map<String, dynamic>) item) {
    try {
      return item(json as Map<String, dynamic>);
    } on Object {
      return null;
    }
  }

  Future<Paged<T>> _page<T>(
    String path,
    T Function(Map<String, dynamic>) item, {
    Map<String, String?> query = const {},
    String? cursor,
  }) async {
    final json = await _call('GET', path, query: {...query, 'cursor': cursor});
    return _read(
      () => (items: [for (final each in json['items'] as List) ?_entry(each, item)], next: json['next'] as String?),
    );
  }

  Future<String> nonce() async {
    final json = await _call('POST', '/v1/nonces');
    return _read(() => json['nonce'] as String);
  }

  /// [born] is asked for when the account is new.
  Future<({String token, String accountId})> signIn(String idToken, {({int year, int month})? born}) async {
    final json = await _call(
      'POST',
      '/v1/sessions',
      body: {
        'id_token': idToken,
        'born': ?(born == null ? null : {'year': born.year, 'month': born.month}),
      },
    );
    return _read(() => (token: json['token'] as String, accountId: json['account_id'] as String));
  }

  Future<Me> me() async {
    final json = await _call('GET', '/v1/me');
    return _read(() => Me.fromJson(json));
  }

  Future<Profile> profile(String handle) async {
    final json = await _call('GET', '/v1/profiles/${Uri.encodeComponent(handle)}');
    return _read(() => Profile.fromJson(json));
  }

  /// Most trained with first, or newest first with [search].
  Future<Paged<Published>> plans({Place? place, int? days, String? search, String? cursor}) => _page(
    '/v1/plans',
    Published.fromJson,
    query: {'place': place?.name, 'days': days?.toString(), 'q': search},
    cursor: cursor,
  );

  Future<Paged<Published>> profilePlans(String handle, {String? cursor}) =>
      _page('/v1/profiles/${Uri.encodeComponent(handle)}/plans', Published.fromJson, cursor: cursor);

  Future<Paged<Published>> myPlans({String? cursor}) => _page('/v1/me/plans', Published.fromJson, cursor: cursor);

  Future<Paged<Person>> following({String? cursor}) => _page('/v1/me/following', Person.fromJson, cursor: cursor);

  Future<Paged<Person>> followers({String? cursor}) => _page('/v1/me/followers', Person.fromJson, cursor: cursor);

  Future<Paged<Person>> friends({String? cursor}) => _page('/v1/me/friends', Person.fromJson, cursor: cursor);

  /// How many one follows, is followed by (counted to 1001) and has blocked.
  Future<({int following, int followers, int blocked})> counts() async {
    final json = await _call('GET', '/v1/me/counts');
    return _read(
      () => (following: json['following'] as int, followers: json['followers'] as int, blocked: json['blocked'] as int),
    );
  }

  /// A code to show someone: who reads it within ten minutes is a friend at once. Never logged or kept.
  Future<String> friendCode() async {
    final json = await _call('POST', '/v1/me/friend-code');
    return _read(() => json['code'] as String);
  }

  Future<Paged<Person>> blocks({String? cursor}) => _page('/v1/me/blocks', Person.fromJson, cursor: cursor);

  /// The plan and its file.
  Future<({Published summary, String file})> plan(String id) async {
    final json = await _call('GET', '/v1/plans/${Uri.encodeComponent(id)}');
    return _read(
      () => (
        summary: Published.fromJson(json['summary'] as Map<String, dynamic>),
        file: jsonEncode(json['plan'] as Map<String, dynamic>),
      ),
    );
  }
}
