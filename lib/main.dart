import 'dart:convert';

import 'package:csv/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const int tarif = 21000;
const int fee = 2500;
const String securityPin = 'admin123';
const String accountsStorageKey = 'accounts_v1';
const List<String> months = <String>[
  'Januari',
  'Februari',
  'Maret',
  'April',
  'Mei',
  'Juni',
  'Juli',
  'Agustus',
  'September',
  'Oktober',
  'November',
  'Desember',
];
const Map<String, String> dusunNames = <String, String>{
  'kepundungan': 'Dusun Kepundungan',
  'sumberjo': 'Dusun Sumberjo',
  'pekulo': 'Dusun Pekulo',
};
const Map<String, List<String>> dusunRws = <String, List<String>>{
  'kepundungan': <String>['RW 01', 'RW 02'],
  'sumberjo': <String>['RW 01', 'RW 02', 'RW 03', 'RW 04'],
  'pekulo': <String>['RW 01', 'RW 02', 'RW 03', 'RW 04'],
};

Map<String, dynamic> _asMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((dynamic k, dynamic v) => MapEntry(k.toString(), v));
  }
  return <String, dynamic>{};
}

List<Map<String, dynamic>> _asMapList(dynamic value) {
  if (value is List) {
    return value.map<Map<String, dynamic>>(_asMap).toList();
  }
  return <Map<String, dynamic>>[];
}

String _asString(dynamic value, {String fallback = ''}) {
  if (value == null) return fallback;
  return value.toString();
}

List<String> _asStringList(dynamic value) {
  if (value is! List) return <String>[];
  return value
      .map<String>((dynamic e) => e.toString().trim().toUpperCase())
      .where((String e) => e.isNotEmpty)
      .toSet()
      .toList()
    ..sort();
}

String _normalizeAreaScope({
  required String dusunKey,
  required List<String> rws,
  String rt = '',
}) {
  final String rwPart = _asStringList(rws).join('|');
  final String rtPart = rt.trim().toUpperCase();
  return '${dusunKey.trim().toLowerCase()}::$rwPart::$rtPart';
}

String? _validateUniqueAccount({
  required List<Map<String, dynamic>> accounts,
  required String username,
  required String dusunKey,
  required List<String> rws,
  String rt = '',
  String? ignoreId,
}) {
  final String uname = username.trim().toLowerCase();
  final String targetDusun = dusunKey.trim().toLowerCase();
  final Set<String> targetRws = _asStringList(rws).toSet();
  final String targetRt = rt.trim().toUpperCase();
  final String targetScope =
      _normalizeAreaScope(dusunKey: targetDusun, rws: rws, rt: targetRt);

  for (final Map<String, dynamic> acc in accounts) {
    if (ignoreId != null && _asString(acc['id']) == ignoreId) continue;
    final String accUser = _asString(acc['username']).trim().toLowerCase();
    if (accUser != uname) continue;

    final String accDusun = _asString(acc['dusun']).trim().toLowerCase();
    if (accDusun != targetDusun) continue;

    final Set<String> accRws = _asStringList(acc['rws']).toSet();
    final String accRt = _asString(acc['rt']).trim().toUpperCase();
    final String accScope = _asString(acc['areaScope']);

    final bool sameScope = accScope == targetScope;
    final bool overlapRw = accRws.intersection(targetRws).isNotEmpty;
    final bool sameRt = targetRt.isNotEmpty && accRt == targetRt;

    if (sameScope || overlapRw || sameRt) {
      final String rwText = targetRws.join(', ');
      final String rtText = targetRt.isNotEmpty ? ' / $targetRt' : '';
      return 'Username "$username" sudah terdaftar pada ${dusunNames[targetDusun] ?? targetDusun} ($rwText$rtText).';
    }
  }
  return null;
}

String periodKey(int year, int month) =>
    '$year-${month.toString().padLeft(2, '0')}';

String periodLabel(String key) {
  final List<String> p = key.split('-');
  if (p.length < 2) return key;
  final int m = int.tryParse(p[1]) ?? 1;
  return '${months[(m - 1).clamp(0, 11)]} ${p[0]}';
}

String shortPeriodLabel(String key) {
  final List<String> p = key.split('-');
  if (p.length < 2) return key;
  final int m = int.tryParse(p[1]) ?? 1;
  return '${months[(m - 1).clamp(0, 11)].substring(0, 3)} ${p[0]}';
}

String rupiah(num value) {
  final String s = value.round().toString();
  return 'Rp ${s.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.')}';
}

String formatDateTimeId(String iso) {
  final DateTime? dt = DateTime.tryParse(iso)?.toLocal();
  if (dt == null) return '-';
  final String d = dt.day.toString().padLeft(2, '0');
  final String m = dt.month.toString().padLeft(2, '0');
  final String h = dt.hour.toString().padLeft(2, '0');
  final String min = dt.minute.toString().padLeft(2, '0');
  return '$d-$m-${dt.year} $h:$min';
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const IuranApp());
}

class IuranApp extends StatelessWidget {
  const IuranApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Penagihan Iuran Sampah',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff047857)),
          scaffoldBackgroundColor: const Color(0xfff1f5f9),
          visualDensity: VisualDensity.compact,
          textTheme: const TextTheme(
            displayLarge: TextStyle(fontSize: 25, height: 1.2),
            displayMedium: TextStyle(fontSize: 22, height: 1.2),
            displaySmall: TextStyle(fontSize: 20, height: 1.2),
            headlineLarge: TextStyle(fontSize: 19, height: 1.2),
            headlineMedium: TextStyle(fontSize: 17, height: 1.2),
            headlineSmall: TextStyle(fontSize: 16, height: 1.2),
            titleLarge: TextStyle(fontSize: 17, height: 1.2, fontWeight: FontWeight.w600),
            titleMedium: TextStyle(fontSize: 14, height: 1.2, fontWeight: FontWeight.w600),
            titleSmall: TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w600),
            bodyLarge: TextStyle(fontSize: 13, height: 1.25),
            bodyMedium: TextStyle(fontSize: 12, height: 1.25),
            bodySmall: TextStyle(fontSize: 11, height: 1.2),
            labelLarge: TextStyle(fontSize: 12, height: 1.15, fontWeight: FontWeight.w600),
            labelMedium: TextStyle(fontSize: 11, height: 1.15),
            labelSmall: TextStyle(fontSize: 10, height: 1.1),
          ),
          checkboxTheme: const CheckboxThemeData(
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
          ),
          listTileTheme: const ListTileThemeData(
            dense: true,
            minVerticalPadding: 4,
            contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          ),
          appBarTheme: const AppBarTheme(
              backgroundColor: Color(0xff065f46),
              foregroundColor: Colors.white),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: const Color(0xfff8fafc),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            isDense: true,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          ),
        ),
        home: const AppHome(),
      );
}

class AppHome extends StatefulWidget {
  const AppHome({super.key});
  @override
  State<AppHome> createState() => _AppHomeState();
}

class _AppHomeState extends State<AppHome> {
  SharedPreferences? prefs;
  List<Map<String, dynamic>> customers = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> accounts = <Map<String, dynamic>>[];
  String activeAccountId = '';
  Map<String, dynamic> ledger = <String, dynamic>{};
  Map<String, dynamic> stopped = <String, dynamic>{};
  Map<String, dynamic> customMembers = <String, dynamic>{};
  Map<String, dynamic> customerEdits = <String, dynamic>{};
  Map<String, dynamic> deletedCustomers = <String, dynamic>{};
  String username = 'petugas',
      password = '123456',
      officer = 'Petugas Lapangan';
  String dusun = 'kepundungan';
  String rtScope = '';
  List<String> rwList = <String>[];
  bool configured = false, loading = true;
  int billingStartYear = DateTime.now().year;
  int billingStart = 0;
  int year = DateTime.now().year, month = DateTime.now().month;
  int tab = 0;
  String search = '';
  String statusFilter = 'all';
  String rtFilter = 'ALL';
  String rwFilter = 'ALL';
  String arrearsSearch = '';
  String get devicePeriodKey =>
      periodKey(DateTime.now().year, DateTime.now().month);
  final TextEditingController searchCtl = TextEditingController();
  final TextEditingController arrearsSearchCtl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    searchCtl.dispose();
    arrearsSearchCtl.dispose();
    super.dispose();
  }

  String _scopedKey(String baseKey, String accountId) {
    if (accountId.isEmpty || accountId == 'ACC-LEGACY') return baseKey;
    return '${baseKey}_acc_$accountId';
  }

  Future<void> _load() async {
    prefs = await SharedPreferences.getInstance();
    final String raw = await rootBundle.loadString('assets/customers.json');
    final Map<String, dynamic> decoded = _asMap(jsonDecode(raw));
    final List<Map<String, dynamic>> list = <Map<String, dynamic>>[];
    final Set<String> seenIds = <String>{};

    decoded.forEach((String key, dynamic value) {
      for (final Map<String, dynamic> item in _asMapList(value)) {
        final Map<String, dynamic> map = Map<String, dynamic>.from(item);
        String id = _asString(map['id']);
        if (seenIds.contains(id)) {
          final String dusunStr = _asString(map['dusun']);
          final String prefix =
              dusunStr.length >= 3 ? dusunStr.substring(0, 3) : dusunStr;
          id = '$id-${prefix.toUpperCase()}';
          map['id'] = id;
        }
        seenIds.add(id);
        list.add(<String, dynamic>{...map, 'storageKey': key});
      }
    });

    customers = list;
    configured = prefs!.getBool('configured') ?? false;
    username = prefs!.getString('username') ?? 'petugas';
    password = prefs!.getString('password') ?? '123456';
    officer = prefs!.getString('officer') ?? 'Petugas Lapangan';
    dusun = prefs!.getString('dusun') ?? 'kepundungan';
    rwList = _asStringList(prefs!.getStringList('rws') ?? <String>[]);
    billingStartYear = prefs!.getInt('billingStartYear') ?? DateTime.now().year;
    billingStart = prefs!.getInt('billingStart') ?? 0;

    accounts = _readAccounts();
    if (accounts.isEmpty && configured) {
      const String legacyId = 'ACC-LEGACY';
      accounts = <Map<String, dynamic>>[
        <String, dynamic>{
          'id': legacyId,
          'officer': officer,
          'username': username,
          'password': password,
          'dusun': dusun,
          'rws': List<String>.from(rwList),
          'rt': '',
          'areaScope': _normalizeAreaScope(dusunKey: dusun, rws: rwList),
        }
      ];
      await _saveAccounts();
      activeAccountId = legacyId;
      await prefs!.setString('activeAccountId', activeAccountId);
    } else {
      activeAccountId = prefs!.getString('activeAccountId') ??
          (accounts.isNotEmpty ? _asString(accounts.first['id']) : '');
      final Map<String, dynamic>? activeAcc = _findAccountById(activeAccountId);
      if (activeAcc != null) {
        _applyAccountToState(activeAcc);
      }
    }

    _loadAccountData(activeAccountId);
    if (mounted) setState(() => loading = false);
  }

  List<Map<String, dynamic>> _readAccounts() {
    try {
      final String? raw = prefs?.getString(accountsStorageKey);
      if (raw == null || raw.trim().isEmpty) return <Map<String, dynamic>>[];
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! List) return <Map<String, dynamic>>[];
      return decoded.map<Map<String, dynamic>>(_asMap).toList();
    } catch (_) {
      return <Map<String, dynamic>>[];
    }
  }

  Future<void> _saveAccounts() async {
    await prefs!.setString(accountsStorageKey, jsonEncode(accounts));
  }

  Map<String, dynamic>? _findAccountById(String id) {
    for (final Map<String, dynamic> acc in accounts) {
      if (_asString(acc['id']) == id) return acc;
    }
    return null;
  }

  void _applyAccountToState(Map<String, dynamic> acc) {
    activeAccountId = _asString(acc['id']);
    officer = _asString(acc['officer'], fallback: 'Petugas Lapangan');
    username = _asString(acc['username'], fallback: 'petugas');
    password = _asString(acc['password'], fallback: '123456');
    dusun = _asString(acc['dusun'], fallback: 'kepundungan');
    rwList = _asStringList(acc['rws']);
    rtScope = _asString(acc['rt']).trim().toUpperCase();
    rwFilter = 'ALL';
    rtFilter = 'ALL';
  }

  void _loadAccountData(String accountId) {
    ledger = _readMap(_scopedKey('ledger', accountId));
    stopped = _readMap(_scopedKey('stopped', accountId));
    customMembers = _readMap(_scopedKey('custom', accountId));
    customerEdits = _readMap(_scopedKey('customerEdits', accountId));
    deletedCustomers = _readMap(_scopedKey('deletedCustomers', accountId));
  }

  Map<String, dynamic> _readMap(String key) {
    try {
      return _asMap(jsonDecode(prefs?.getString(key) ?? '{}'));
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<void> _save() async {
    await Future.wait<bool>(<Future<bool>>[
      prefs!.setString(
          _scopedKey('ledger', activeAccountId), jsonEncode(ledger)),
      prefs!.setString(
          _scopedKey('stopped', activeAccountId), jsonEncode(stopped)),
      prefs!.setString(
          _scopedKey('custom', activeAccountId), jsonEncode(customMembers)),
      prefs!.setString(_scopedKey('customerEdits', activeAccountId),
          jsonEncode(customerEdits)),
      prefs!.setString(_scopedKey('deletedCustomers', activeAccountId),
          jsonEncode(deletedCustomers)),
    ]);
  }

  String get billingStartKey => periodKey(billingStartYear, billingStart + 1);

  List<Map<String, dynamic>> get areaCustomers {
    final List<Map<String, dynamic>> all = <Map<String, dynamic>>[
      ...customers,
      ...customMembers.values.expand<Map<String, dynamic>>(_asMapList),
    ];
    return all.map<Map<String, dynamic>>((Map<String, dynamic> c) {
      final String id = _asString(c['id']);
      return <String, dynamic>{
        ...c,
        ..._asMap(customerEdits[id]),
      };
    }).where((Map<String, dynamic> c) {
      final String id = _asString(c['id']);
      final String key =
          _asString(c['storageKey'], fallback: '${c['dusun']}_${c['rw']}');
      final bool rwOk = rwList.contains(_asString(c['rw']).toUpperCase());
      final bool rtOk =
          rtScope.isEmpty || _asString(c['rt']).trim().toUpperCase() == rtScope;
      return deletedCustomers[id] != true &&
          key.startsWith('${dusun}_') &&
          rwOk &&
          rtOk;
    }).toList();
  }

  List<String> get availableRws {
    final Set<String> set = <String>{};
    for (final Map<String, dynamic> c in areaCustomers) {
      final String rw = _asString(c['rw']).trim();
      if (rw.isNotEmpty) set.add(rw);
    }
    return set.toList()..sort();
  }

  List<String> get availableRts {
    final Set<String> set = <String>{};
    for (final Map<String, dynamic> c in areaCustomers) {
      if (rwFilter != 'ALL' && _asString(c['rw']) != rwFilter) continue;
      final String rt = _asString(c['rt']).trim();
      if (rt.isNotEmpty) set.add(rt);
    }
    return set.toList()..sort();
  }

  List<Map<String, dynamic>> get baseFilteredCustomers {
    final String q = search.toLowerCase();
    return areaCustomers.where((Map<String, dynamic> c) {
      if (rwFilter != 'ALL' && _asString(c['rw']) != rwFilter) return false;
      if (rtFilter != 'ALL' && _asString(c['rt']) != rtFilter) return false;
      return q.isEmpty ||
          '${c['name']} ${c['id']} ${c['rt']}'.toLowerCase().contains(q);
    }).toList();
  }

  List<Map<String, dynamic>> get visibleCustomers {
    final String currentFilterKey = periodKey(year, month);
    return baseFilteredCustomers.where((Map<String, dynamic> c) {
      final bool stoppedNow = isStoppedFor(c);
      final bool paid = isPaid(c);
      final List<String> arrears = arrearsFor(c);
      switch (statusFilter) {
        case 'unpaid':
          return !stoppedNow && !isBeforeStart(currentFilterKey) && !paid;
        case 'paid':
          return !stoppedNow && paid;
        case 'arrears':
          return !stoppedNow && arrears.isNotEmpty;
        case 'stopped':
          return stoppedNow;
        default:
          return true;
      }
    }).toList();
  }

  Map<String, dynamic> records(String id) => _asMap(ledger[id]);

  Map<String, dynamic>? record(String id, String key) {
    final dynamic r = records(id)[key];
    return r == null ? null : _asMap(r);
  }

  bool hasAnyPayment(String id) =>
      records(id).values.any((dynamic v) => v is Map && v['paid'] == true);

  bool isStoppedAt(Map<String, dynamic> c, String targetKey) {
    final dynamic raw = stopped[c['id']];
    if (raw == null) return false;
    final Map<String, dynamic> info = _asMap(raw);
    return targetKey.compareTo(_asString(info['stoppedFrom'])) >= 0;
  }

  bool isStoppedFor(Map<String, dynamic> c) =>
      isStoppedAt(c, periodKey(year, month));

  List<String> arrearsFor(Map<String, dynamic> c, {String? upToExclusiveKey}) {
    final String limitKey = upToExclusiveKey ?? periodKey(year, month);
    final List<String> result = <String>[];
    final Map<String, dynamic> rec = records(_asString(c['id']));
    final dynamic rawStop = stopped[c['id']];
    final Map<String, dynamic>? stopInfo =
        rawStop == null ? null : _asMap(rawStop);

    int y = billingStartYear;
    int m = billingStart + 1;
    while (periodKey(y, m).compareTo(limitKey) < 0) {
      final String key = periodKey(y, m);
      if (stopInfo != null &&
          key.compareTo(_asString(stopInfo['stoppedFrom'])) >= 0) {
        break;
      }
      if (_asMap(rec[key])['paid'] != true) {
        result.add(key);
      }
      m++;
      if (m > 12) {
        m = 1;
        y++;
      }
    }
    return result;
  }

  bool isPaid(Map<String, dynamic> c) =>
      record(_asString(c['id']), periodKey(year, month))?['paid'] == true;

  bool isBeforeStart(String key) => key.compareTo(billingStartKey) < 0;

  int get activeCount => baseFilteredCustomers
      .where((Map<String, dynamic> c) => !isStoppedFor(c))
      .length;

  int get paidCount => baseFilteredCustomers
      .where((Map<String, dynamic> c) => !isStoppedFor(c) && isPaid(c))
      .length;

  int get unpaidCount => baseFilteredCustomers
      .where((Map<String, dynamic> c) =>
          !isStoppedFor(c) &&
          !isBeforeStart(periodKey(year, month)) &&
          !isPaid(c))
      .length;

  int get arrearsCustomerCount => baseFilteredCustomers
      .where((Map<String, dynamic> c) =>
          !isStoppedFor(c) && arrearsFor(c).isNotEmpty)
      .length;

  int get stoppedCustomerCount => baseFilteredCustomers
      .where((Map<String, dynamic> c) => isStoppedFor(c))
      .length;

  int get totalArrears => areaCustomers.fold<int>(
      0, (int sum, Map<String, dynamic> c) => sum + arrearsFor(c).length * tarif);

  void toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<String?> _registerAccount({
    required String name,
    required String user,
    required String pass,
    required String area,
    required List<String> rws,
    String rt = '',
    bool switchToNew = true,
  }) async {
    final String cleanName = name.trim();
    final String cleanUser = user.trim();
    final List<String> cleanRws = _asStringList(rws);
    final String cleanRt = rt.trim().toUpperCase();

    if (cleanName.isEmpty ||
        cleanUser.isEmpty ||
        pass.isEmpty ||
        cleanRws.isEmpty) {
      return 'Lengkapi nama petugas, username, password, dan minimal satu RW.';
    }

    final String? conflict = _validateUniqueAccount(
      accounts: accounts,
      username: cleanUser,
      dusunKey: area,
      rws: cleanRws,
      rt: cleanRt,
    );
    if (conflict != null) return conflict;

    final String id = 'ACC-${DateTime.now().millisecondsSinceEpoch}';
    final Map<String, dynamic> account = <String, dynamic>{
      'id': id,
      'officer': cleanName,
      'username': cleanUser,
      'password': pass,
      'dusun': area,
      'rws': cleanRws,
      'rt': cleanRt,
      'areaScope':
          _normalizeAreaScope(dusunKey: area, rws: cleanRws, rt: cleanRt),
      'createdAt': DateTime.now().toIso8601String(),
    };

    accounts.add(account);
    await _saveAccounts();

    if (switchToNew) {
      _applyAccountToState(account);
      _loadAccountData(activeAccountId);
      configured = true;
      await prefs!.setBool('configured', true);
      await prefs!.setBool('loggedIn', true);
      await prefs!.setString('activeAccountId', activeAccountId);
      await prefs!.setString('officer', officer);
      await prefs!.setString('username', username);
      await prefs!.setString('password', password);
      await prefs!.setString('dusun', dusun);
      await prefs!.setStringList('rws', rwList);
    }

    if (mounted) setState(() {});
    return null;
  }

  Future<void> _configure(String name, String user, String pass, String area,
      List<String> rws) async {
    final String? err = await _registerAccount(
      name: name,
      user: user,
      pass: pass,
      area: area,
      rws: rws,
      switchToNew: true,
    );
    if (err != null) {
      toast(err);
      return;
    }
    toast('Akun wilayah berhasil disimpan.');
  }

  Future<void> _handleLogin(
      String u, String p, String? selectedAccountId) async {
    final String cleanU = u.trim().toLowerCase();
    List<Map<String, dynamic>> matches;

    if (selectedAccountId != null && selectedAccountId.isNotEmpty) {
      final Map<String, dynamic>? acc = _findAccountById(selectedAccountId);
      matches = acc == null
          ? <Map<String, dynamic>>[]
          : <Map<String, dynamic>>[acc];
    } else {
      matches = accounts
          .where((Map<String, dynamic> a) =>
              _asString(a['username']).trim().toLowerCase() == cleanU)
          .toList();
    }

    if (matches.isEmpty) {
      toast('Username atau akun tidak ditemukan.');
      return;
    }

    Map<String, dynamic>? chosen;
    if (matches.length == 1) {
      chosen = matches.first;
    } else {
      if (!mounted) return;
      chosen = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
          title: const Text('Pilih Wilayah Akun'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: matches.map<Widget>((Map<String, dynamic> a) {
                final String dLabel = dusunNames[_asString(a['dusun'])] ??
                    _asString(a['dusun']);
                final String rws = _asStringList(a['rws']).join(', ');
                final String rt = _asString(a['rt']);
                return ListTile(
                  title: Text(_asString(a['officer'])),
                  subtitle:
                      Text('$dLabel • $rws${rt.isNotEmpty ? ' / $rt' : ''}'),
                  onTap: () => Navigator.pop(ctx, a),
                );
              }).toList(),
            ),
          ),
          actions: <Widget>[
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Batal')),
          ],
        ),
      );
      if (chosen == null) return;
    }

    if (_asString(chosen['password']) != p) {
      toast('Kata sandi tidak sesuai.');
      return;
    }

    _applyAccountToState(chosen);
    _loadAccountData(activeAccountId);
    await prefs!.setBool('loggedIn', true);
    await prefs!.setString('activeAccountId', activeAccountId);
    await prefs!.setString('officer', officer);
    await prefs!.setString('username', username);
    await prefs!.setString('password', password);
    await prefs!.setString('dusun', dusun);
    await prefs!.setStringList('rws', rwList);
    if (mounted) setState(() {});
  }

  Future<void> _openRegisterAccountDialog() async {
    final TextEditingController nameCtl = TextEditingController();
    final TextEditingController userCtl = TextEditingController();
    final TextEditingController passCtl = TextEditingController();
    final TextEditingController rtCtl = TextEditingController();
    String area = dusunNames.containsKey(dusun) ? dusun : 'kepundungan';
    final Set<String> selectedRws = <String>{dusunRws[area]!.first};

    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setD) => AlertDialog(
          title: const Text('Daftarkan Akun Wilayah Baru'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  TextField(
                      controller: nameCtl,
                      decoration:
                          const InputDecoration(labelText: 'Nama petugas')),
                  const SizedBox(height: 8),
                  TextField(
                      controller: userCtl,
                      decoration: const InputDecoration(
                          labelText: 'Username (unik per wilayah)')),
                  const SizedBox(height: 8),
                  TextField(
                      controller: passCtl,
                      obscureText: true,
                      decoration:
                          const InputDecoration(labelText: 'Kata sandi')),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: area,
                    decoration: const InputDecoration(labelText: 'Dusun'),
                    items: dusunNames.entries
                        .map<DropdownMenuItem<String>>(
                            (MapEntry<String, String> e) =>
                                DropdownMenuItem<String>(
                                    value: e.key, child: Text(e.value)))
                        .toList(),
                    onChanged: (String? v) => setD(() {
                      area = v ?? area;
                      selectedRws
                        ..clear()
                        ..add(dusunRws[area]!.first);
                    }),
                  ),
                  const SizedBox(height: 8),
                  const Text('Pilih RW tugas (bisa multi-RW):',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  ...dusunRws[area]!.map<Widget>((String r) => CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(r),
                        value: selectedRws.contains(r),
                        onChanged: (bool? v) => setD(() => v == true
                            ? selectedRws.add(r)
                            : selectedRws.remove(r)),
                      )),
                  const SizedBox(height: 8),
                  TextField(
                    controller: rtCtl,
                    decoration: const InputDecoration(
                        labelText: 'RT khusus (opsional, misal RT 01)'),
                  ),
                ],
              ),
            ),
          ),
          actions: <Widget>[
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Batal')),
            FilledButton(
              onPressed: () async {
                final String? err = await _registerAccount(
                  name: nameCtl.text,
                  user: userCtl.text,
                  pass: passCtl.text,
                  area: area,
                  rws: selectedRws.toList(),
                  rt: rtCtl.text,
                  switchToNew: false,
                );
                if (err != null) {
                  toast(err);
                  return;
                }
                if (ctx.mounted) Navigator.pop(ctx);
                toast('Akun wilayah baru tersimpan & siap digunakan.');
              },
              child: const Text('Simpan Akun'),
            ),
          ],
        ),
      ),
    );
    nameCtl.dispose();
    userCtl.dispose();
    passCtl.dispose();
    rtCtl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!configured) return SetupPage(onSave: _configure);
    if (prefs!.getBool('loggedIn') != true) {
      return LoginPage(
        accounts: accounts,
        onLogin: _handleLogin,
        onRegister: _openRegisterAccountDialog,
        onReset: _resetDevice,
      );
    }

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool isWide = constraints.maxWidth >= 800;
        final Widget bodyContent = IndexedStack(
          index: tab,
          children: <Widget>[
            _customersTab(),
            _arrearsTab(),
            _recapTab(),
            _settingsTab(),
          ],
        );

        return Scaffold(
          appBar: AppBar(
            toolbarHeight: 54,
            title: Row(children: <Widget>[
              ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: Image.asset('assets/app_logo.png',
                      width: 34, height: 34)),
              const SizedBox(width: 8),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                    const Text('BUMDes Pundung Wangi',
                        style: TextStyle(
                            fontSize: 11,
                            color: Color(0xffffd54f),
                            fontWeight: FontWeight.bold)),
                    Text(
                        'Unit Layanan Sampah • $officer (${rwList.join(', ')}${rtScope.isNotEmpty ? ' / $rtScope' : ''})',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.bold)),
                  ]))
            ]),
            actions: <Widget>[
              IconButton(
                  tooltip: 'Ganti Akun / Keluar',
                  onPressed: () async {
                    await prefs!.setBool('loggedIn', false);
                    setState(() {});
                  },
                  icon: const Icon(Icons.logout))
            ],
          ),
          body: isWide
              ? Row(
                  children: <Widget>[
                    NavigationRail(
                      selectedIndex: tab,
                      onDestinationSelected: (int v) =>
                          setState(() => tab = v),
                      labelType: NavigationRailLabelType.all,
                      minWidth: 66,
                      groupAlignment: -0.85,
                      backgroundColor: Colors.white,
                      destinations: const <NavigationRailDestination>[
                        NavigationRailDestination(
                          icon: Icon(Icons.people_alt_outlined),
                          selectedIcon: Icon(Icons.people),
                          label: Text('Tagihan'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.warning_amber_outlined),
                          selectedIcon: Icon(Icons.warning_amber),
                          label: Text('Piutang'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.assessment_outlined),
                          selectedIcon: Icon(Icons.assessment),
                          label: Text('Rekap'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.settings_outlined),
                          selectedIcon: Icon(Icons.settings),
                          label: Text('Pengaturan'),
                        ),
                      ],
                    ),
                    const VerticalDivider(thickness: 1, width: 1),
                    Expanded(child: bodyContent),
                  ],
                )
              : bodyContent,
          bottomNavigationBar: isWide
              ? null
              : NavigationBar(
                  selectedIndex: tab,
                  onDestinationSelected: (int v) => setState(() => tab = v),
                  destinations: const <NavigationDestination>[
                    NavigationDestination(
                        icon: Icon(Icons.people_alt_outlined),
                        selectedIcon: Icon(Icons.people),
                        label: 'Tagihan'),
                    NavigationDestination(
                        icon: Icon(Icons.warning_amber_outlined),
                        selectedIcon: Icon(Icons.warning_amber),
                        label: 'Piutang'),
                    NavigationDestination(
                        icon: Icon(Icons.assessment_outlined),
                        selectedIcon: Icon(Icons.assessment),
                        label: 'Rekap'),
                    NavigationDestination(
                        icon: Icon(Icons.settings_outlined),
                        selectedIcon: Icon(Icons.settings),
                        label: 'Pengaturan'),
                  ]),
        );
      },
    );
  }

  Widget _customersTab() {
    final String currentFilterKey = periodKey(year, month);
    final List<String> rws = availableRws;
    final String activeRw = rws.contains(rwFilter) ? rwFilter : 'ALL';
    final List<String> rts = availableRts;
    final String activeRt = rts.contains(rtFilter) ? rtFilter : 'ALL';

    return Column(children: <Widget>[
      Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          color: const Color(0xff065f46),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                    '${dusunNames[dusun]} - ${rwList.join(', ')}${rtScope.isNotEmpty ? ' / $rtScope' : ''}',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.bold)),
                Text('Petugas: $officer (@$username)',
                    style: const TextStyle(
                        color: Color(0xffd1fae5), fontSize: 12)),
                const SizedBox(height: 8),
                Row(children: <Widget>[
                  Expanded(child: _periodDropdown()),
                  const SizedBox(width: 6),
                  IconButton.filledTonal(
                    tooltip: 'Impor pelanggan CSV',
                    onPressed: _importCustomersCsv,
                    icon: const Icon(Icons.file_upload_outlined),
                  ),
                  const SizedBox(width: 4),
                  FilledButton.tonalIcon(
                      onPressed: _addCustomer,
                      icon: const Icon(Icons.person_add_alt_1),
                      label: const Text('Tambah'))
                ])
              ])),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 7, 12, 3),
        child: TextField(
            controller: searchCtl,
            onChanged: (String v) => setState(() => search = v),
            decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                suffixIcon: search.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          searchCtl.clear();
                          setState(() => search = '');
                        },
                      )
                    : null,
                hintText: 'Cari nama atau ID pelanggan...',
                isDense: true,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8)))),
      ),
      Padding(
          padding: const EdgeInsets.fromLTRB(12, 3, 12, 3),
          child: Row(children: <Widget>[
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: activeRw,
                isDense: true,
                decoration: const InputDecoration(
                  labelText: 'Filter RW',
                  isDense: true,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                ),
                items: <DropdownMenuItem<String>>[
                  const DropdownMenuItem<String>(
                      value: 'ALL', child: Text('Semua RW')),
                  ...rws.map<DropdownMenuItem<String>>(
                      (String r) => DropdownMenuItem<String>(
                            value: r,
                            child: Text(r),
                          )),
                ],
                onChanged: (String? v) => setState(() {
                  rwFilter = v ?? 'ALL';
                  rtFilter = 'ALL';
                }),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: activeRt,
                isDense: true,
                decoration: const InputDecoration(
                  labelText: 'Filter RT',
                  isDense: true,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                ),
                items: <DropdownMenuItem<String>>[
                  const DropdownMenuItem<String>(
                      value: 'ALL', child: Text('Semua RT')),
                  ...rts.map<DropdownMenuItem<String>>(
                      (String r) => DropdownMenuItem<String>(
                            value: r,
                            child: Text(r),
                          )),
                ],
                onChanged: (String? v) => setState(() => rtFilter = v ?? 'ALL'),
              ),
            ),
          ])),
      SizedBox(
        height: 38,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          children: <Widget>[
            _filterChip('all', 'Semua (${baseFilteredCustomers.length})',
                const Color(0xff047857)),
            const SizedBox(width: 6),
            _filterChip('unpaid', 'Belum Bayar ($unpaidCount)', Colors.red),
            const SizedBox(width: 6),
            _filterChip('paid', 'Lunas ($paidCount)', Colors.green.shade700),
            const SizedBox(width: 6),
            _filterChip('arrears', 'Menunggak ($arrearsCustomerCount)',
                Colors.deepOrange),
            if (stoppedCustomerCount > 0) ...<Widget>[
              const SizedBox(width: 6),
              _filterChip('stopped', 'Nonaktif ($stoppedCustomerCount)',
                  Colors.grey.shade700),
            ],
          ],
        ),
      ),
      Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _stat('Pelanggan', '$activeCount', Colors.blue),
                _stat('Sudah lunas', '$paidCount', Colors.green),
                _stat('Belum bayar', '$unpaidCount', Colors.red)
              ])),
      Expanded(
          child: visibleCustomers.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const Text('Tidak ada pelanggan pada filter ini.'),
                      if (statusFilter != 'all' ||
                          rtFilter != 'ALL' ||
                          rwFilter != 'ALL' ||
                          search.isNotEmpty)
                        TextButton.icon(
                          onPressed: () {
                            searchCtl.clear();
                            setState(() {
                              search = '';
                              statusFilter = 'all';
                              rtFilter = 'ALL';
                              rwFilter = 'ALL';
                            });
                          },
                          icon: const Icon(Icons.filter_alt_off),
                          label: const Text('Reset Filter'),
                        ),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                  itemCount: visibleCustomers.length,
                  itemBuilder: (BuildContext ctx, int i) {
                    final Map<String, dynamic> c = visibleCustomers[i];
                    final bool stoppedNow = isStoppedFor(c);
                    final bool paid = isPaid(c);
                    final List<String> arrears = arrearsFor(c);
                    final bool hasHistory = hasAnyPayment(_asString(c['id']));
                    return Card(
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                            child: Row(children: <Widget>[
                              CircleAvatar(
                                  radius: 17,
                                  backgroundColor: stoppedNow
                                      ? Colors.grey.shade200
                                      : paid
                                          ? Colors.green.shade50
                                          : Colors.orange.shade50,
                                  child: Icon(
                                      stoppedNow
                                          ? Icons.pause_circle
                                          : paid
                                              ? Icons.check_circle
                                              : Icons.receipt_long,
                                      color: stoppedNow
                                          ? Colors.grey
                                          : paid
                                              ? Colors.green
                                              : Colors.orange)),
                              const SizedBox(width: 8),
                              Expanded(
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                    Text(_asString(c['name']),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold)),
                                    Text(
                                        '${c['id']} - ${c['rw']} / ${c['rt']}',
                                        style: const TextStyle(
                                            fontSize: 11,
                                            color: Colors.black54)),
                                    if (_asString(c['alamat'] ?? c['address'])
                                        .trim()
                                        .isNotEmpty)
                                      Text(
                                          _asString(
                                              c['alamat'] ?? c['address']),
                                          style: const TextStyle(
                                              fontSize: 11,
                                              color: Colors.black54)),
                                    const SizedBox(height: 4),
                                    Wrap(
                                        spacing: 5,
                                        runSpacing: 4,
                                        children: <Widget>[
                                          _pill(
                                              stoppedNow
                                                  ? 'NONAKTIF'
                                                  : paid
                                                      ? 'LUNAS'
                                                      : isBeforeStart(
                                                              currentFilterKey)
                                                          ? 'BELUM MULAI'
                                                          : 'BELUM BAYAR',
                                              stoppedNow
                                                  ? Colors.grey
                                                  : paid
                                                      ? Colors.green
                                                      : Colors.red),
                                          if (!stoppedNow && arrears.isNotEmpty)
                                            _pill(
                                                'Tunggakan ${arrears.length} bln',
                                                Colors.deepOrange)
                                        ])
                                  ])),
                              PopupMenuButton<String>(
                                tooltip: 'Kelola pelanggan',
                                onSelected: (String action) {
                                  if (action == 'edit') _editCustomer(c);
                                  if (action == 'delete') _deleteCustomer(c);
                                  if (action == 'stop') {
                                    _setCustomerStatus(c, true);
                                  }
                                  if (action == 'activate') {
                                    _setCustomerStatus(c, false);
                                  }
                                },
                                itemBuilder: (BuildContext context) =>
                                    <PopupMenuEntry<String>>[
                                  const PopupMenuItem<String>(
                                      value: 'edit',
                                      child: ListTile(
                                          leading: Icon(Icons.edit),
                                          title: Text('Edit data'))),
                                  PopupMenuItem<String>(
                                      value: stoppedNow ? 'activate' : 'stop',
                                      child: ListTile(
                                          leading: Icon(stoppedNow
                                              ? Icons.play_circle_outline
                                              : Icons.pause_circle_outline),
                                          title: Text(stoppedNow
                                              ? 'Aktifkan layanan'
                                              : 'Nonaktifkan layanan'))),
                                  const PopupMenuItem<String>(
                                      value: 'delete',
                                      child: ListTile(
                                          leading: Icon(Icons.delete_outline,
                                              color: Colors.red),
                                          title: Text('Hapus pelanggan'))),
                                ],
                              ),
                              if (!stoppedNow)
                                Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      IconButton(
                                          visualDensity: VisualDensity.compact,
                                          constraints: const BoxConstraints(
                                              minWidth: 40, minHeight: 40),
                                          padding: EdgeInsets.zero,
                                          onPressed: () => _paymentDialog(c,
                                              initialSelectedKey:
                                                  currentFilterKey),
                                          icon: const Icon(Icons.payments,
                                              color: Color(0xff047857)),
                                          tooltip: 'Bayar bulan'),
                                      if (hasHistory)
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: <Widget>[
                                            IconButton(
                                                visualDensity:
                                                    VisualDensity.compact,
                                                constraints:
                                                    const BoxConstraints(
                                                        minWidth: 36,
                                                        minHeight: 36),
                                                padding: EdgeInsets.zero,
                                                onPressed: () =>
                                                    _openReceiptPicker(c,
                                                        preferredKey:
                                                            currentFilterKey),
                                                icon: const Icon(Icons.receipt,
                                                    size: 20,
                                                    color: Color(0xff0369a1)),
                                                tooltip: 'Lihat Kwitansi'),
                                            IconButton(
                                                visualDensity:
                                                    VisualDensity.compact,
                                                constraints:
                                                    const BoxConstraints(
                                                        minWidth: 36,
                                                        minHeight: 36),
                                                padding: EdgeInsets.zero,
                                                onPressed: () =>
                                                    _cancelPayment(c),
                                                icon: const Icon(
                                                    Icons.edit_note,
                                                    size: 20,
                                                    color: Colors.orange),
                                                tooltip: 'Batalkan pembayaran'),
                                          ],
                                        ),
                                    ])
                            ])));
                  }))
    ]);
  }

  Widget _filterChip(String value, String label, Color color) {
    final bool selected = statusFilter == value;
    return FilterChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: selected ? FontWeight.bold : FontWeight.normal,
          color: selected ? Colors.white : Colors.black87,
        ),
      ),
      selected: selected,
      showCheckmark: false,
      selectedColor: color,
      backgroundColor: Colors.white,
      side: BorderSide(color: selected ? color : Colors.grey.shade300),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      onSelected: (_) => setState(() => statusFilter = value),
    );
  }

  Widget _arrearsTab() {
    final String q = arrearsSearch.toLowerCase();
    final List<Map<String, dynamic>> debtors = <Map<String, dynamic>>[];
    int totalPiutangNominal = 0;
    int totalPiutangMonths = 0;

    for (final Map<String, dynamic> c in areaCustomers) {
      if (isStoppedFor(c)) continue;
      final List<String> list = arrearsFor(c);
      if (list.isEmpty) continue;
      totalPiutangMonths += list.length;
      totalPiutangNominal += list.length * tarif;
      if (q.isEmpty ||
          '${c['name']} ${c['id']} ${c['rt']}'.toLowerCase().contains(q)) {
        debtors.add(<String, dynamic>{...c, 'arrearsList': list});
      }
    }

    debtors.sort((Map<String, dynamic> a, Map<String, dynamic> b) =>
        (b['arrearsList'] as List<String>)
            .length
            .compareTo((a['arrearsList'] as List<String>).length));

    return Column(children: <Widget>[
      Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          color: const Color(0xff9a3412),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text('Daftar Piutang / Tunggakan Pelanggan',
                    style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 16)),
                Text(
                    '${dusunNames[dusun]} - ${rwList.join(', ')} (s/d sebelum ${months[month - 1]} $year)',
                    style: const TextStyle(
                        color: Color(0xffffedd5), fontSize: 12)),
                const SizedBox(height: 10),
                Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: .2),
                        borderRadius: BorderRadius.circular(10)),
                    child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          Text(
                              '${debtors.length} pelanggan ($totalPiutangMonths bln)',
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 12)),
                          Text(rupiah(totalPiutangNominal),
                              style: const TextStyle(
                                  color: Color(0xfffde047),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15)),
                        ]))
              ])),
      Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          child: TextField(
              controller: arrearsSearchCtl,
              onChanged: (String v) => setState(() => arrearsSearch = v),
              decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: arrearsSearch.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            arrearsSearchCtl.clear();
                            setState(() => arrearsSearch = '');
                          },
                        )
                      : null,
                  hintText: 'Cari pelanggan menunggak...',
                  isDense: true))),
      Expanded(
          child: debtors.isEmpty
              ? const Center(child: Text('Tidak ada data piutang / tunggakan.'))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                  itemCount: debtors.length,
                  itemBuilder: (BuildContext ctx, int i) {
                    final Map<String, dynamic> c = debtors[i];
                    final List<String> list = c['arrearsList'] as List<String>;
                    final int nominal = list.length * tarif;
                    return Card(
                        margin: const EdgeInsets.symmetric(vertical: 5),
                        child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(children: <Widget>[
                              CircleAvatar(
                                  backgroundColor: Colors.deepOrange.shade50,
                                  child: Text('${list.length}',
                                      style: const TextStyle(
                                          color: Colors.deepOrange,
                                          fontWeight: FontWeight.bold))),
                              const SizedBox(width: 10),
                              Expanded(
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                    Text(_asString(c['name']),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold)),
                                    Text(
                                        '${c['id']} - ${c['rw']} / ${c['rt']}',
                                        style: const TextStyle(
                                            fontSize: 11,
                                            color: Colors.black54)),
                                    if (_asString(c['alamat'] ?? c['address'])
                                        .trim()
                                        .isNotEmpty)
                                      Text(
                                          _asString(
                                              c['alamat'] ?? c['address']),
                                          style: const TextStyle(
                                              fontSize: 11,
                                              color: Colors.black54)),
                                    const SizedBox(height: 4),
                                    Text(
                                        'Tunggakan: ${list.map(shortPeriodLabel).join(', ')}',
                                        style: const TextStyle(
                                            fontSize: 11,
                                            color: Colors.deepOrange,
                                            fontWeight: FontWeight.w600)),
                                    Text('Total: ${rupiah(nominal)}',
                                        style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold)),
                                  ])),
                              FilledButton.tonalIcon(
                                  onPressed: () => _paymentDialog(c,
                                      arrearsOnly: true,
                                      presetKeys: list.toSet()),
                                  icon: const Icon(Icons.payments, size: 18),
                                  label: const Text('Bayar'))
                            ])));
                  }))
    ]);
  }

  Widget _periodDropdown() => Row(children: <Widget>[
        Expanded(
            child: DropdownButtonFormField<int>(
                initialValue: month,
                dropdownColor: Colors.white,
                decoration: const InputDecoration(
                    labelText: 'Bulan',
                    filled: true,
                    fillColor: Colors.white,
                    isDense: true),
                items: List<DropdownMenuItem<int>>.generate(
                    12,
                    (int i) => DropdownMenuItem<int>(
                        value: i + 1, child: Text(months[i]))),
                onChanged: (int? v) => setState(() => month = v ?? month))),
        const SizedBox(width: 8),
        SizedBox(
            width: 100,
            child: DropdownButtonFormField<int>(
                initialValue: year,
                decoration: const InputDecoration(
                    labelText: 'Tahun',
                    filled: true,
                    fillColor: Colors.white,
                    isDense: true),
                items: List<int>.generate(
                        7, (int i) => DateTime.now().year - 3 + i)
                    .map<DropdownMenuItem<int>>((int y) =>
                        DropdownMenuItem<int>(value: y, child: Text('$y')))
                    .toList(),
                onChanged: (int? v) => setState(() => year = v ?? year))),
      ]);

  Widget _stat(String label, String value, Color color) => Expanded(
      child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 6),
          decoration: BoxDecoration(
              color: color.withValues(alpha: .08),
              borderRadius: BorderRadius.circular(12)),
          child: Column(children: <Widget>[
            Text(value,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 16, color: color)),
            const SizedBox(height: 2),
            Text(label,
                textAlign: TextAlign.center,
                softWrap: true,
                maxLines: 2,
                style: const TextStyle(fontSize: 11, height: 1.2))
          ])));

  Widget _pill(String text, Color color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
          color: color.withValues(alpha: .1),
          borderRadius: BorderRadius.circular(20)),
      child: Text(text,
          softWrap: true,
          style: TextStyle(
              color: color,
              fontSize: 10,
              height: 1.2,
              fontWeight: FontWeight.bold)));

  Future<Set<String>?> _openMultiPeriodPicker({
    required BuildContext context,
    required String customerName,
    required Map<String, dynamic> rec,
    required Map<String, dynamic>? stopInfo,
    required Set<String> initialSelected,
    required int initialYear,
    bool arrearsOnly = false,
  }) async {
    int pickerYear = initialYear;
    final Set<String> tempSelected = Set<String>.from(initialSelected);
    final String currentKey = periodKey(year, month);
    final int minYear = billingStartYear;
    final int maxYear = DateTime.now().year + 2;
    final List<int> yearsList =
        List<int>.generate(maxYear - minYear + 1, (int i) => minYear + i);

    return showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setPicker) {
          final List<String> availableInYear = <String>[];
          for (int m = 1; m <= 12; m++) {
            final String key = periodKey(pickerYear, m);
            if (isBeforeStart(key)) continue;
            if (_asMap(rec[key])['paid'] == true) continue;
            if (stopInfo != null &&
                key.compareTo(_asString(stopInfo['stoppedFrom'])) >= 0) {
              continue;
            }
            if (arrearsOnly && key.compareTo(currentKey) >= 0) {
              continue;
            }
            availableInYear.add(key);
          }

          final List<String> sortedPreview = tempSelected.toList()..sort();

          return Padding(
            padding: EdgeInsets.fromLTRB(
                18, 4, 18, MediaQuery.of(ctx).viewInsets.bottom + 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                    arrearsOnly
                        ? 'Pilih Bulan Piutang - $customerName'
                        : 'Pilih Bulan & Tahun - $customerName',
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                SizedBox(
                  height: 38,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: yearsList.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                    itemBuilder: (_, int idx) {
                      final int y = yearsList[idx];
                      final int countInY = tempSelected
                          .where((String k) => k.startsWith('$y-'))
                          .length;
                      return ChoiceChip(
                        label: Text(countInY > 0 ? '$y ($countInY)' : '$y'),
                        selected: pickerYear == y,
                        onSelected: (_) => setPicker(() => pickerYear = y),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),
                if (availableInYear.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                      child: Text(
                        arrearsOnly
                            ? 'Tidak ada tunggakan pada tahun $pickerYear.'
                            : 'Tidak ada bulan tagihan tersisa di tahun $pickerYear.',
                        style: const TextStyle(color: Colors.black54),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: BoxConstraints(
                        maxHeight: MediaQuery.of(ctx).size.height * .38),
                    child: GridView.builder(
                      shrinkWrap: true,
                      itemCount: availableInYear.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        childAspectRatio: 2.15,
                      ),
                      itemBuilder: (_, int idx) {
                        final String key = availableInYear[idx];
                        final int mIdx = int.parse(key.split('-')[1]) - 1;
                        final bool isSel = tempSelected.contains(key);
                        final bool isArr = key.compareTo(currentKey) < 0;
                        return InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => setPicker(() => isSel
                              ? tempSelected.remove(key)
                              : tempSelected.add(key)),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 6),
                            decoration: BoxDecoration(
                              color: isSel
                                  ? const Color(0xff047857)
                                  : isArr
                                      ? Colors.orange.shade50
                                      : const Color(0xfff8fafc),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isSel
                                    ? const Color(0xff047857)
                                    : isArr
                                        ? Colors.orange.shade300
                                        : Colors.grey.shade300,
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                Text(
                                  months[mIdx],
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color:
                                        isSel ? Colors.white : Colors.black87,
                                  ),
                                ),
                                Text(
                                  isArr ? 'Piutang' : '$pickerYear',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: isSel
                                        ? Colors.white70
                                        : isArr
                                            ? Colors.deepOrange
                                            : Colors.black54,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 10),
                if (sortedPreview.isNotEmpty)
                  Text(
                    'Terpilih (${sortedPreview.length} bln): ${sortedPreview.map(shortPeriodLabel).join(', ')}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xff047857),
                        fontWeight: FontWeight.w600),
                  ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => Navigator.pop(ctx, tempSelected),
                    icon: const Icon(Icons.check),
                    label: Text('GUNAKAN (${tempSelected.length} BULAN)'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _paymentDialog(
    Map<String, dynamic> c, {
    String? initialSelectedKey,
    bool arrearsOnly = false,
    Set<String>? presetKeys,
  }) async {
    String method = 'Tunai';
    final Map<String, dynamic> rec = records(_asString(c['id']));
    final dynamic rawStop = stopped[c['id']];
    final Map<String, dynamic>? stopInfo =
        rawStop == null ? null : _asMap(rawStop);
    final String currentKey = periodKey(year, month);
    bool payCurrent = !arrearsOnly && _asMap(rec[currentKey])['paid'] != true;
    final Set<String> selected = <String>{};

    if (presetKeys != null && presetKeys.isNotEmpty) {
      selected
          .addAll(presetKeys.where((String k) => k.compareTo(currentKey) < 0));
    } else if (initialSelectedKey != null &&
        initialSelectedKey != currentKey &&
        !isBeforeStart(initialSelectedKey) &&
        _asMap(rec[initialSelectedKey])['paid'] != true &&
        initialSelectedKey.compareTo(currentKey) < 0 &&
        (stopInfo == null ||
            initialSelectedKey.compareTo(_asString(stopInfo['stoppedFrom'])) <
                0)) {
      selected.add(initialSelectedKey);
    }

    int defaultPickerYear = DateTime.now().year;
    if (selected.isNotEmpty) {
      final String firstSorted = (selected.toList()..sort()).first;
      defaultPickerYear =
          int.tryParse(firstSorted.split('-')[0]) ?? defaultPickerYear;
    }

    await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (BuildContext ctx) =>
            StatefulBuilder(builder: (BuildContext ctx, StateSetter setModal) {
              final List<String> sortedKeys = selected.toList()..sort();
              final Set<String> allKeys = <String>{...selected};
              if (payCurrent && _asMap(rec[currentKey])['paid'] != true) {
                allKeys.add(currentKey);
              }
              final List<String> sortedAllKeys = allKeys.toList()..sort();
              final String arrearsSummary = sortedKeys.isEmpty
                  ? 'Belum memilih bulan piutang'
                  : '${sortedKeys.length} bulan piutang: ${sortedKeys.map(shortPeriodLabel).join(', ')}';
              final String currentLabel = shortPeriodLabel(currentKey);
              final bool currentAlreadyPaid =
                  _asMap(rec[currentKey])['paid'] == true;

              return Padding(
                padding: EdgeInsets.fromLTRB(
                    18, 8, 18, MediaQuery.of(ctx).viewInsets.bottom + 20),
                child: SingleChildScrollView(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                      Text('Pembayaran Iuran - ${c['name']}',
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold)),
                      Text('${c['id']} - ${c['rw']} / ${c['rt']}',
                          style: const TextStyle(
                              color: Colors.black54, fontSize: 12)),
                      const SizedBox(height: 14),
                      if (!arrearsOnly) ...<Widget>[
                        const Text('1. Pembayaran Bulan Berjalan',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          value: !currentAlreadyPaid && payCurrent,
                          onChanged: currentAlreadyPaid
                              ? null
                              : (bool? v) =>
                                  setModal(() => payCurrent = v ?? false),
                          title: Text('$currentLabel (bulan berjalan)'),
                          subtitle: Text(currentAlreadyPaid
                              ? 'Bulan berjalan sudah lunas.'
                              : 'Jika tidak dibayar, otomatis menjadi piutang pada bulan berikutnya.'),
                          controlAffinity: ListTileControlAffinity.leading,
                        ),
                        const Divider(),
                      ],
                      const Text('2. Pembayaran Piutang',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () async {
                          final Set<String>? picked =
                              await _openMultiPeriodPicker(
                            context: ctx,
                            customerName: _asString(c['name']),
                            rec: rec,
                            stopInfo: stopInfo,
                            initialSelected: selected,
                            initialYear: defaultPickerYear,
                            arrearsOnly: true,
                          );
                          if (picked != null) {
                            setModal(() {
                              selected
                                ..clear()
                                ..addAll(picked.where(
                                    (String k) => k.compareTo(currentKey) < 0));
                              if (selected.isNotEmpty) {
                                final String s =
                                    (selected.toList()..sort()).first;
                                defaultPickerYear =
                                    int.tryParse(s.split('-')[0]) ??
                                        defaultPickerYear;
                              }
                            });
                          }
                        },
                        child: InputDecorator(
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.history,
                                color: Colors.deepOrange),
                            suffixIcon: const Icon(Icons.arrow_drop_down),
                            filled: true,
                            fillColor: const Color(0xfffff7ed),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                          child: Text(arrearsSummary,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 14)),
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                          'Pilih satu atau beberapa bulan piutang yang ingin dilunasi.',
                          style:
                              TextStyle(fontSize: 11, color: Colors.black54)),
                      const SizedBox(height: 14),
                      const Text('Metode Pembayaran',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Wrap(
                          spacing: 8,
                          children: <String>['Tunai', 'QRIS / Transfer']
                              .map<Widget>((String v) => ChoiceChip(
                                  label: Text(v),
                                  selected: method == v,
                                  onSelected: (_) =>
                                      setModal(() => method = v)))
                              .toList()),
                      const SizedBox(height: 14),
                      Text(
                          'Bulan berjalan: ${payCurrent && !currentAlreadyPaid ? 1 : 0} bulan'),
                      Text('Piutang dibayar: ${sortedKeys.length} bulan'),
                      Text('Total bulan dibayar: ${sortedAllKeys.length}',
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text('Total: ${rupiah(sortedAllKeys.length * tarif)}',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 19,
                              color: Color(0xff047857))),
                      const SizedBox(height: 14),
                      SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                              onPressed: () async {
                                final List<String> keys = sortedAllKeys;
                                if (keys.isEmpty) {
                                  toast(
                                      'Pilih bulan berjalan atau minimal satu bulan piutang.');
                                  return;
                                }
                                final Map<String, dynamic> latest =
                                    records(_asString(c['id']));
                                if (keys.any((String k) =>
                                    _asMap(latest[k])['paid'] == true)) {
                                  toast(
                                      'Ada bulan yang sudah lunas. Muat ulang pilihan bulan.');
                                  if (ctx.mounted) Navigator.pop(ctx);
                                  return;
                                }
                                final String now =
                                    DateTime.now().toIso8601String();
                                final String group =
                                    'KWT-${DateTime.now().millisecondsSinceEpoch}';
                                for (final String k in keys) {
                                  final bool isArrears =
                                      k.compareTo(currentKey) < 0;
                                  latest[k] = <String, dynamic>{
                                    'paid': true,
                                    'paidAt': now,
                                    'paidInPeriod': currentKey,
                                    'method': method,
                                    'paymentType':
                                        isArrears ? 'arrears' : 'current',
                                    'paymentGroupId': group,
                                    'batchMonths': keys.length,
                                    'nominal': tarif,
                                  };
                                }
                                ledger[_asString(c['id'])] = latest;
                                await _save();
                                if (ctx.mounted) Navigator.pop(ctx);
                                setState(() {});
                                if (mounted) {
                                  await _showReceiptDialog(
                                    c: c,
                                    paidKeys: keys,
                                    method: method,
                                    paidAtIso: now,
                                    receiptNo: group,
                                  );
                                }
                              },
                              icon: const Icon(Icons.check),
                              label: const Text('SIMPAN PEMBAYARAN')))
                    ])),
              );
            }));
  }

  Future<void> _openReceiptPicker(Map<String, dynamic> c,
      {String? preferredKey}) async {
    final Map<String, dynamic> rec = records(_asString(c['id']));
    final List<MapEntry<String, dynamic>> paidEntries = rec.entries
        .where((MapEntry<String, dynamic> e) =>
            e.value is Map && e.value['paid'] == true)
        .toList()
      ..sort((MapEntry<String, dynamic> a, MapEntry<String, dynamic> b) =>
          b.key.compareTo(a.key));

    if (paidEntries.isEmpty) {
      toast('Belum ada riwayat pembayaran untuk pelanggan ini.');
      return;
    }

    if (preferredKey != null && _asMap(rec[preferredKey])['paid'] == true) {
      final Map<String, dynamic> info = _asMap(rec[preferredKey]);
      final String groupId = _asString(info['paymentGroupId']);
      List<String> keys = <String>[preferredKey];
      if (groupId.isNotEmpty) {
        keys = paidEntries
            .where((MapEntry<String, dynamic> e) =>
                _asString(_asMap(e.value)['paymentGroupId']) == groupId)
            .map<String>((MapEntry<String, dynamic> e) => e.key)
            .toList()
          ..sort();
      }
      await _showReceiptDialog(
        c: c,
        paidKeys: keys,
        method: _asString(info['method'], fallback: 'Tunai'),
        paidAtIso: _asString(info['paidAt']),
        receiptNo: groupId.isNotEmpty
            ? groupId
            : 'KWT-${c['id']}-${preferredKey.replaceAll('-', '')}',
      );
      return;
    }

    String chosenKey = paidEntries.first.key;
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setD) => AlertDialog(
          title: const Text('Pilih Bulan Kwitansi'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('Pelanggan: ${c['name']}'),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: chosenKey,
                isExpanded: true,
                decoration:
                    const InputDecoration(labelText: 'Periode yang sudah lunas'),
                items: paidEntries
                    .map<DropdownMenuItem<String>>(
                        (MapEntry<String, dynamic> e) =>
                            DropdownMenuItem<String>(
                              value: e.key,
                              child: Text(
                                  '${periodLabel(e.key)} (${_asString(_asMap(e.value)['method'], fallback: 'Tunai')})'),
                            ))
                    .toList(),
                onChanged: (String? v) =>
                    setD(() => chosenKey = v ?? chosenKey),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Tutup')),
            FilledButton.icon(
              onPressed: () async {
                Navigator.pop(ctx);
                final Map<String, dynamic> info = _asMap(rec[chosenKey]);
                final String groupId = _asString(info['paymentGroupId']);
                List<String> keys = <String>[chosenKey];
                if (groupId.isNotEmpty) {
                  keys = paidEntries
                      .where((MapEntry<String, dynamic> e) =>
                          _asString(_asMap(e.value)['paymentGroupId']) ==
                          groupId)
                      .map<String>((MapEntry<String, dynamic> e) => e.key)
                      .toList()
                    ..sort();
                }
                await _showReceiptDialog(
                  c: c,
                  paidKeys: keys,
                  method: _asString(info['method'], fallback: 'Tunai'),
                  paidAtIso: _asString(info['paidAt']),
                  receiptNo: groupId.isNotEmpty
                      ? groupId
                      : 'KWT-${c['id']}-${chosenKey.replaceAll('-', '')}',
                );
              },
              icon: const Icon(Icons.receipt_long),
              label: const Text('Buka Kwitansi'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showReceiptDialog({
    required Map<String, dynamic> c,
    required List<String> paidKeys,
    required String method,
    required String paidAtIso,
    required String receiptNo,
  }) async {
    final List<String> sortedKeys = paidKeys.toList()..sort();
    final int total = sortedKeys.length * tarif;
    final String formattedDate = formatDateTimeId(paidAtIso);
    final String periodeText = sortedKeys.map(periodLabel).join(', ');
    final String phone = _asString(c['telp']).trim();

    final String waText = '''*KWITANSI PEMBAYARAN IURAN SAMPAH*
*BUMDes Pundung Wangi - Unit Layanan Sampah*
Desa Kepundungan, Kec. Srono, Banyuwangi
----------------------------------------
No. Kwitansi : $receiptNo
Tanggal Bayar: $formattedDate
ID Pelanggan : ${c['id']}
Nama         : ${c['name']}
Alamat       : ${dusunNames[dusun]} (${c['rw']} / ${c['rt']})
Bulan Iuran  : $periodeText (${sortedKeys.length} bln)
Metode Bayar : $method
*Total Bayar : ${rupiah(total)}*
Status       : *LUNAS*
----------------------------------------
Petugas Penagih: $officer
Terima kasih atas partisipasi menjaga kebersihan lingkungan.''';

    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xff065f46),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Column(
                  children: <Widget>[
                    Text('BUMDes PUNDUNG WANGI',
                        style: TextStyle(
                            color: Color(0xffffd54f),
                            fontWeight: FontWeight.bold,
                            fontSize: 12)),
                    Text('KWITANSI IURAN SAMPAH',
                        style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 15)),
                    Text('Unit Layanan Sampah Desa Kepundungan',
                        style: TextStyle(color: Colors.white70, fontSize: 11)),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xfff8fafc),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _receiptLine('No. Kwitansi', receiptNo),
                    _receiptLine('Waktu Bayar', formattedDate),
                    const Divider(height: 14),
                    _receiptLine('ID Pelanggan', _asString(c['id'])),
                    _receiptLine('Nama', _asString(c['name'])),
                    _receiptLine('Wilayah',
                        '${dusunNames[dusun]} (${c['rw']} / ${c['rt']})'),
                    if (phone.isNotEmpty) _receiptLine('No. Telp/WA', phone),
                    const Divider(height: 14),
                    _receiptLine(
                        'Bulan (${sortedKeys.length} bln)', periodeText),
                    _receiptLine('Metode', method),
                    _receiptLine('Petugas', officer),
                    const Divider(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        const Text('TOTAL LUNAS',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 14)),
                        Text(rupiah(total),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 17,
                                color: Color(0xff047857))),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: waText));
                  toast('Teks kwitansi disalin, siap tempel ke WhatsApp.');
                },
                icon: const Icon(Icons.copy, size: 18),
                label: const Text('SALIN TEKS KWITANSI (WA)'),
              ),
              const SizedBox(height: 6),
              FilledButton.icon(
                onPressed: () => _shareReceiptPdf(
                  c: c,
                  paidKeys: sortedKeys,
                  method: method,
                  formattedDate: formattedDate,
                  receiptNo: receiptNo,
                  total: total,
                ),
                icon: const Icon(Icons.picture_as_pdf, size: 18),
                label: const Text('CETAK / BAGIKAN PDF KWITANSI'),
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Tutup')),
        ],
      ),
    );
  }

  Widget _receiptLine(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2.5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SizedBox(
              width: 96,
              child: Text(label,
                  style: const TextStyle(fontSize: 12, color: Colors.black54)),
            ),
            const Text(': ',
                style: TextStyle(fontSize: 12, color: Colors.black54)),
            Expanded(
              child: Text(value,
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      );

  Future<void> _shareReceiptPdf({
    required Map<String, dynamic> c,
    required List<String> paidKeys,
    required String method,
    required String formattedDate,
    required String receiptNo,
    required int total,
  }) async {
    final pw.Document doc = pw.Document();
    final String periodeText = paidKeys.map(periodLabel).join(', ');
    final String qrData =
        'KWITANSI|$receiptNo|BUMDes Pundung Wangi|${c['id']}|${c['name']}|$periodeText|$total|$method|$officer';

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a5,
        margin: const pw.EdgeInsets.all(20),
        build: (pw.Context ctx) => pw.Container(
          padding: const pw.EdgeInsets.all(14),
          decoration: pw.BoxDecoration(
            border:
                pw.Border.all(color: PdfColor.fromHex('#065f46'), width: 1.5),
            borderRadius: pw.BorderRadius.circular(8),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: <pw.Widget>[
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(10),
                color: PdfColor.fromHex('#065f46'),
                child: pw.Column(
                  children: <pw.Widget>[
                    pw.Text('BUMDes PUNDUNG WANGI - DESA KEPUNDUNGAN',
                        style: const pw.TextStyle(
                            color: PdfColors.amber,
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 10)),
                    pw.SizedBox(height: 2),
                    pw.Text('KWITANSI PEMBAYARAN IURAN SAMPAH',
                        style: const pw.TextStyle(
                            color: PdfColors.white,
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 12)),
                    pw.Text('Unit Layanan Sampah - Kec. Srono, Banyuwangi',
                        style: const pw.TextStyle(
                            color: PdfColors.white, fontSize: 8.5)),
                  ],
                ),
              ),
              pw.SizedBox(height: 12),
              pw.Text('No. Kwitansi : $receiptNo',
                  style: const pw.TextStyle(
                      fontWeight: pw.FontWeight.bold, fontSize: 9.5)),
              pw.Text('Tanggal Bayar : $formattedDate',
                  style: const pw.TextStyle(fontSize: 9.5)),
              pw.Divider(height: 14, color: PdfColors.grey400),
              pw.Text('Sudah Terima Dari : ${c['name']} (${c['id']})',
                  style: const pw.TextStyle(
                      fontWeight: pw.FontWeight.bold, fontSize: 10)),
              pw.SizedBox(height: 3),
              pw.Text(
                  'Alamat Wilayah    : ${dusunNames[dusun]} - ${c['rw']} / ${c['rt']}',
                  style: const pw.TextStyle(fontSize: 9.5)),
              pw.SizedBox(height: 3),
              pw.Text(
                  'Untuk Pembayaran  : Iuran Sampah (${paidKeys.length} bulan)',
                  style: const pw.TextStyle(fontSize: 9.5)),
              pw.SizedBox(height: 2),
              pw.Text('Rincian Bulan     : $periodeText',
                  style: const pw.TextStyle(fontSize: 9.5)),
              pw.SizedBox(height: 3),
              pw.Text('Metode Pembayaran : $method',
                  style: const pw.TextStyle(fontSize: 9.5)),
              pw.SizedBox(height: 12),
              pw.Container(
                width: double.infinity,
                padding:
                    const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: pw.BoxDecoration(
                  color: PdfColor.fromHex('#ecfdf5'),
                  border: pw.Border.all(color: PdfColor.fromHex('#047857')),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: <pw.Widget>[
                    pw.Text('NOMINAL DIBAYAR (LUNAS)',
                        style: pw.TextStyle(
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 10,
                            color: PdfColor.fromHex('#065f46'))),
                    pw.Text(rupiah(total),
                        style: pw.TextStyle(
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 13,
                            color: PdfColor.fromHex('#065f46'))),
                  ],
                ),
              ),
              pw.Spacer(),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: <pw.Widget>[
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: <pw.Widget>[
                      pw.BarcodeWidget(
                        barcode: pw.Barcode.qrCode(),
                        data: qrData,
                        width: 65,
                        height: 65,
                      ),
                      pw.SizedBox(height: 3),
                      pw.Text('Bukti Sah Digital BUMDes',
                          style: const pw.TextStyle(
                              fontSize: 7.5, color: PdfColors.grey700)),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    children: <pw.Widget>[
                      pw.Text('Petugas Penagih,',
                          style: const pw.TextStyle(fontSize: 9)),
                      pw.SizedBox(height: 28),
                      pw.Text(officer,
                          style: const pw.TextStyle(
                              fontWeight: pw.FontWeight.bold, fontSize: 10)),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    await Printing.sharePdf(
      bytes: await doc.save(),
      filename:
          'Kwitansi_${c['id']}_${_asString(c['name']).replaceAll(' ', '_')}.pdf',
    );
  }

  Future<void> _cancelPayment(Map<String, dynamic> c) async {
    final List<MapEntry<String, dynamic>> paidRecords = records(_asString(c['id']))
        .entries
        .where((MapEntry<String, dynamic> e) => _asMap(e.value)['paid'] == true)
        .toList()
      ..sort((MapEntry<String, dynamic> a, MapEntry<String, dynamic> b) =>
          b.key.compareTo(a.key));
    if (paidRecords.isEmpty) {
      toast('Tidak ada pembayaran untuk dibatalkan.');
      return;
    }

    final String currentSelectedKey = periodKey(year, month);
    String selected = paidRecords
            .any((MapEntry<String, dynamic> e) => e.key == currentSelectedKey)
        ? currentSelectedKey
        : paidRecords.first.key;

    await showDialog<void>(
        context: context,
        builder: (BuildContext ctx) => StatefulBuilder(
              builder: (BuildContext ctx, StateSetter setD) => AlertDialog(
                title: const Text('Batalkan Pembayaran'),
                content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('Pelanggan: ${c['name']}'),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: selected,
                        isExpanded: true,
                        decoration: const InputDecoration(
                            labelText: 'Pilih bulan yang dibatalkan'),
                        items: paidRecords
                            .map<DropdownMenuItem<String>>(
                                (MapEntry<String, dynamic> e) =>
                                    DropdownMenuItem<String>(
                                      value: e.key,
                                      child: Text(periodLabel(e.key),
                                          overflow: TextOverflow.ellipsis),
                                    ))
                            .toList(),
                        onChanged: (String? v) =>
                            setD(() => selected = v ?? selected),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Pembayaran akan langsung dibatalkan dan status bulan kembali menjadi BELUM BAYAR.',
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                    ]),
                actions: <Widget>[
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Kembali')),
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(foregroundColor: Colors.red),
                    onPressed: () async {
                      final Map<String, dynamic> map =
                          records(_asString(c['id']));
                      if (!map.containsKey(selected) ||
                          _asMap(map[selected])['paid'] != true) {
                        toast(
                            'Pembayaran tidak ditemukan atau sudah dibatalkan.');
                        if (ctx.mounted) Navigator.pop(ctx);
                        return;
                      }
                      map.remove(selected);
                      if (map.isEmpty) {
                        ledger.remove(_asString(c['id']));
                      } else {
                        ledger[_asString(c['id'])] = map;
                      }
                      await _save();
                      if (ctx.mounted) Navigator.pop(ctx);
                      setState(() {});
                      toast(
                          'Pembayaran ${periodLabel(selected)} berhasil dibatalkan.');
                    },
                    child: const Text('Ya, Batalkan'),
                  ),
                ],
              ),
            ));
  }

  Future<void> _editCustomer(Map<String, dynamic> customer) async {
    final String id = _asString(customer['id']);
    final TextEditingController name =
        TextEditingController(text: _asString(customer['name']));
    final TextEditingController phone =
        TextEditingController(text: _asString(customer['telp']));
    final TextEditingController rt =
        TextEditingController(text: _asString(customer['rt']));
    final TextEditingController address = TextEditingController(
        text: _asString(customer['alamat'] ?? customer['address']));
    String rw = rwList.contains(customer['rw'])
        ? _asString(customer['rw'])
        : rwList.first;
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setD) => AlertDialog(
                title: const Text('Edit Data Pelanggan'),
                content: SingleChildScrollView(
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                      Text('ID: $id',
                          style: const TextStyle(color: Colors.black54)),
                      const SizedBox(height: 8),
                      TextField(
                          controller: name,
                          decoration:
                              const InputDecoration(labelText: 'Nama pelanggan')),
                      const SizedBox(height: 8),
                      TextField(
                          controller: address,
                          decoration:
                              const InputDecoration(labelText: 'Alamat')),
                      const SizedBox(height: 8),
                      TextField(
                          controller: phone,
                          keyboardType: TextInputType.phone,
                          decoration:
                              const InputDecoration(labelText: 'Nomor telepon')),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                          initialValue: rw,
                          decoration: const InputDecoration(labelText: 'RW'),
                          items: rwList
                              .map<DropdownMenuItem<String>>((String v) =>
                                  DropdownMenuItem<String>(
                                      value: v, child: Text(v)))
                              .toList(),
                          onChanged: (String? v) => setD(() => rw = v ?? rw)),
                      const SizedBox(height: 8),
                      TextField(
                          controller: rt,
                          decoration: const InputDecoration(labelText: 'RT')),
                    ])),
                actions: <Widget>[
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Batal')),
                  FilledButton(
                      onPressed: () async {
                        if (name.text.trim().isEmpty ||
                            rt.text.trim().isEmpty ||
                            !rwList.contains(rw)) {
                          toast('Nama, RT, dan RW harus diisi dengan benar.');
                          return;
                        }
                        customerEdits[id] = <String, dynamic>{
                          'name': name.text.trim(),
                          'alamat': address.text.trim(),
                          'telp': phone.text.trim(),
                          'rw': rw,
                          'rt': rt.text.trim().toUpperCase(),
                          'storageKey': '${customer['dusun']}_$rw',
                        };
                        await _save();
                        if (ctx.mounted) Navigator.pop(ctx);
                        setState(() {});
                        toast('Data pelanggan berhasil diperbarui.');
                      },
                      child: const Text('Simpan Perubahan')),
                ],
              )),
    );
    name.dispose();
    phone.dispose();
    rt.dispose();
    address.dispose();
  }

  Future<void> _setCustomerStatus(
      Map<String, dynamic> customer, bool makeInactive) async {
    final String id = _asString(customer['id']);
    if (makeInactive) {
      final TextEditingController reason = TextEditingController();
      final bool? confirmed = await showDialog<bool>(
          context: context,
          builder: (BuildContext ctx) => AlertDialog(
                title: const Text('Nonaktifkan Pelanggan'),
                content: TextField(
                    controller: reason,
                    decoration: const InputDecoration(
                        labelText: 'Alasan berhenti (opsional)')),
                actions: <Widget>[
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Batal')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Nonaktifkan'))
                ],
              ));
      if (confirmed == true) {
        stopped[id] = <String, dynamic>{
          'stoppedFrom': periodKey(year, month),
          'reason': reason.text.trim(),
          'date': DateTime.now().toIso8601String(),
        };
        await _save();
        setState(() {});
        toast('Pelanggan dinonaktifkan. Riwayat tetap disimpan.');
      }
      reason.dispose();
    } else {
      final bool? confirmed = await showDialog<bool>(
          context: context,
          builder: (BuildContext ctx) => AlertDialog(
                title: const Text('Aktifkan Kembali'),
                content: Text('Aktifkan kembali layanan ${customer['name']}?'),
                actions: <Widget>[
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Batal')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Aktifkan'))
                ],
              ));
      if (confirmed == true) {
        stopped.remove(id);
        await _save();
        setState(() {});
        toast('Layanan pelanggan diaktifkan kembali.');
      }
    }
  }

  Future<void> _deleteCustomer(Map<String, dynamic> customer) async {
    final String id = _asString(customer['id']);
    final TextEditingController pin = TextEditingController();
    final bool? confirmed = await showDialog<bool>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
              title: const Text('Hapus Data Pelanggan'),
              content: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                        'Hapus ${customer['name']} dari daftar pelanggan? Data pembayaran lama tetap disimpan dalam catatan perangkat.'),
                    const SizedBox(height: 10),
                    TextField(
                        controller: pin,
                        obscureText: true,
                        decoration:
                            const InputDecoration(labelText: 'PIN Admin')),
                  ]),
              actions: <Widget>[
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Batal')),
                FilledButton(
                    onPressed: () {
                      if (pin.text != securityPin) {
                        toast('PIN admin salah.');
                        return;
                      }
                      Navigator.pop(ctx, true);
                    },
                    child: const Text('Hapus'))
              ],
            ));
    pin.dispose();
    if (confirmed == true) {
      deletedCustomers[id] = true;
      await _save();
      setState(() {});
      toast('Pelanggan dihapus dari daftar. Riwayat transaksi tidak dihapus.');
    }
  }

  String _csvHeaderKey(String value) => value
      .replaceAll('\uFEFF', '')
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]'), '');

  Future<void> _importCustomersCsv() async {
    try {
      final FilePickerResult? picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: <String>['csv'],
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) return;
      final PlatformFile file = picked.files.single;
      final Uint8List? bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        toast('File CSV tidak dapat dibaca. Coba pilih file lagi.');
        return;
      }
      final String content = utf8.decode(bytes, allowMalformed: true);
      final String firstLine = content.split(RegExp(r'\r?\n')).first;
      final String delimiter = firstLine.contains(';') &&
              firstLine.split(';').length > firstLine.split(',').length
          ? ';'
          : ',';
      final List<List<dynamic>> rows = const CsvToListConverter(
        fieldDelimiter: ',',
        shouldParseNumbers: false,
        eol: '\n',
      ).convert(delimiter == ';' ? content.replaceAll(';', ',') : content);
      if (rows.length < 2) {
        toast('CSV kosong atau hanya berisi judul kolom.');
        return;
      }

      final List<String> headers = rows.first
          .map<String>((dynamic e) => _csvHeaderKey(e.toString()))
          .toList();
      int col(List<String> aliases) => headers.indexWhere(aliases.contains);
      final int idCol =
          col(<String>['id', 'idpelanggan', 'nomorid', 'kodepelanggan']);
      final int nameCol =
          col(<String>['nama', 'namapelanggan', 'namalengkap', 'name']);
      final int addressCol = col(<String>['alamat', 'address']);
      final int rtCol = col(<String>['rt', 'rukuntetangga']);
      final int rwCol = col(<String>['rw', 'rukunwarga']);
      final int phoneCol = col(
          <String>['telp', 'telepon', 'nohp', 'nomortelepon', 'hp', 'phone']);
      if (idCol < 0 || nameCol < 0 || rtCol < 0 || rwCol < 0) {
        toast('Kolom wajib CSV: ID, Nama, RT, dan RW.');
        return;
      }
      String cell(List<dynamic> row, int index) =>
          index >= 0 && index < row.length ? row[index].toString().trim() : '';

      final Set<String> knownIds = <String>{
        ...customers
            .map<String>((Map<String, dynamic> c) =>
                _asString(c['id']).toLowerCase()),
        ...customMembers.values
            .expand<Map<String, dynamic>>(_asMapList)
            .map<String>((Map<String, dynamic> c) =>
                _asString(c['id']).toLowerCase()),
      };
      final String targetKey = '${dusun}_';
      final List<Map<String, dynamic>> additions = <Map<String, dynamic>>[];
      int duplicate = 0, invalid = 0, wrongArea = 0;
      for (final List<dynamic> row in rows.skip(1)) {
        if (row.every((dynamic v) => v.toString().trim().isEmpty)) continue;
        final String idValue = cell(row, idCol).toUpperCase();
        final String nameValue = cell(row, nameCol);
        final String rtValue = cell(row, rtCol).toUpperCase();
        final String rwValue = cell(row, rwCol).toUpperCase();
        if (idValue.isEmpty ||
            nameValue.isEmpty ||
            rtValue.isEmpty ||
            rwValue.isEmpty) {
          invalid++;
          continue;
        }
        if (!rwList.contains(rwValue) ||
            (rtScope.isNotEmpty && rtValue != rtScope)) {
          wrongArea++;
          continue;
        }
        if (!knownIds.add(idValue.toLowerCase())) {
          duplicate++;
          continue;
        }
        additions.add(<String, dynamic>{
          'id': idValue,
          'name': nameValue,
          'dusun': dusun,
          'rw': rwValue,
          'rt': rtValue,
          'telp': cell(row, phoneCol),
          'alamat': cell(row, addressCol),
          'storageKey': '$targetKey$rwValue',
        });
      }
      if (additions.isEmpty) {
        toast(
            'Tidak ada pelanggan baru. Duplikat: $duplicate, data tidak lengkap: $invalid, di luar wilayah: $wrongArea.');
        return;
      }
      if (!mounted) return;
      final bool? confirmed = await showDialog<bool>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
          title: const Text('Konfirmasi Impor CSV'),
          content: Text(
              'Akan ditambahkan ${additions.length} pelanggan ke wilayah tugas Anda.\n\nDuplikat: $duplicate\nData tidak lengkap: $invalid\nRW/RT di luar wilayah tugas: $wrongArea\n\nData pelanggan lama tidak akan ditimpa.'),
          actions: <Widget>[
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Batal')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Impor')),
          ],
        ),
      );
      if (confirmed != true) return;
      for (final Map<String, dynamic> customer in additions) {
        final String key = _asString(customer['storageKey']);
        final List<Map<String, dynamic>> list = _asMapList(customMembers[key]);
        list.add(customer);
        customMembers[key] = list;
      }
      await _save();
      if (!mounted) return;
      setState(() {});
      toast('${additions.length} pelanggan berhasil diimpor.');
    } catch (e) {
      toast('Impor CSV gagal: $e');
    }
  }

  Future<void> _addCustomer() async {
    final TextEditingController name = TextEditingController(),
        id = TextEditingController(),
        phone = TextEditingController(),
        address = TextEditingController(),
        rt = TextEditingController(text: rtScope.isNotEmpty ? rtScope : 'RT 01');
    String rw = rwList.first;
    await showDialog<void>(
        context: context,
        builder: (BuildContext ctx) => StatefulBuilder(
            builder: (BuildContext ctx, StateSetter setD) => AlertDialog(
                    title: const Text('Tambah Pelanggan'),
                    content: SingleChildScrollView(
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                          TextField(
                              controller: id,
                              decoration: const InputDecoration(
                                  labelText: 'ID pelanggan')),
                          const SizedBox(height: 8),
                          TextField(
                              controller: name,
                              decoration: const InputDecoration(
                                  labelText: 'Nama lengkap')),
                          const SizedBox(height: 8),
                          TextField(
                              controller: phone,
                              keyboardType: TextInputType.phone,
                              decoration: const InputDecoration(
                                  labelText: 'Nomor telepon')),
                          const SizedBox(height: 8),
                          TextField(
                              controller: address,
                              decoration:
                                  const InputDecoration(labelText: 'Alamat')),
                          const SizedBox(height: 8),
                          DropdownButtonFormField<String>(
                              initialValue: rw,
                              decoration: const InputDecoration(labelText: 'RW'),
                              items: rwList
                                  .map<DropdownMenuItem<String>>((String v) =>
                                      DropdownMenuItem<String>(
                                          value: v, child: Text(v)))
                                  .toList(),
                              onChanged: (String? v) =>
                                  setD(() => rw = v ?? rw)),
                          const SizedBox(height: 8),
                          TextField(
                              controller: rt,
                              readOnly: rtScope.isNotEmpty,
                              decoration: const InputDecoration(
                                  labelText: 'RT (contoh RT 01)')),
                        ])),
                    actions: <Widget>[
                      TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Batal')),
                      FilledButton(
                          onPressed: () async {
                            if (name.text.trim().isEmpty ||
                                id.text.trim().isEmpty ||
                                !rwList.contains(rw)) {
                              toast('Lengkapi ID, nama, dan RW.');
                              return;
                            }
                            final List<Map<String, dynamic>> existingIds =
                                <Map<String, dynamic>>[
                              ...customers,
                              ...customMembers.values
                                  .expand<Map<String, dynamic>>(_asMapList),
                            ];
                            if (existingIds.any((Map<String, dynamic> c) =>
                                _asString(c['id']).toLowerCase() ==
                                id.text.trim().toLowerCase())) {
                              toast('ID pelanggan sudah digunakan.');
                              return;
                            }
                            final String key = '${dusun}_$rw';
                            final List<Map<String, dynamic>> arr =
                                _asMapList(customMembers[key]);
                            arr.add(<String, dynamic>{
                              'id': id.text.trim().toUpperCase(),
                              'name': name.text.trim(),
                              'dusun': dusun,
                              'rw': rw,
                              'rt': rt.text.trim().toUpperCase(),
                              'telp': phone.text.trim(),
                              'alamat': address.text.trim(),
                              'storageKey': key,
                            });
                            customMembers[key] = arr;
                            await _save();
                            if (ctx.mounted) Navigator.pop(ctx);
                            setState(() {});
                            toast('Pelanggan berhasil ditambahkan.');
                          },
                          child: const Text('Simpan'))
                    ])));
    name.dispose();
    id.dispose();
    phone.dispose();
    address.dispose();
    rt.dispose();
  }

  Widget _recapTab() {
    final String currentFilterKey = periodKey(year, month);
    final List<Map<String, dynamic>> active = areaCustomers
        .where((Map<String, dynamic> c) => !isStoppedFor(c))
        .toList();
    final List<Map<String, dynamic>> paid =
        active.where((Map<String, dynamic> c) => isPaid(c)).toList();
    final List<Map<String, dynamic>> unpaid = active
        .where((Map<String, dynamic> c) =>
            !isBeforeStart(currentFilterKey) && !isPaid(c))
        .toList();
    final List<Map<String, dynamic>> transactions =
        <Map<String, dynamic>>[];
    int paidMonths = 0;
    int currentPeriodMonths = 0;
    int arrearsPaidMonths = 0;

    for (final Map<String, dynamic> c in areaCustomers) {
      final Map<String, dynamic> rec = records(_asString(c['id']));
      rec.forEach((String key, dynamic value) {
        final Map<String, dynamic> v = _asMap(value);
        if (v['paid'] == true && v['paidInPeriod'] == currentFilterKey) {
          paidMonths++;
          if (v['paymentType'] == 'arrears') {
            arrearsPaidMonths++;
          } else {
            currentPeriodMonths++;
          }
          transactions.add(<String, dynamic>{
            ...c,
            'period': key,
            'method': _asString(v['method'], fallback: 'Tunai'),
            'paidAt': _asString(v['paidAt']),
            'paymentType': _asString(v['paymentType'], fallback: 'current'),
          });
        }
      });
    }

    final int calcGross = paidMonths * tarif;
    final int fees = paidMonths * fee;
    final int net = calcGross - fees;
    final int unpaidNominal = unpaid.length * tarif;
    final List<Map<String, dynamic>> arrearsTx = transactions
        .where((Map<String, dynamic> t) => t['paymentType'] == 'arrears')
        .toList();

    return ListView(padding: const EdgeInsets.all(10), children: <Widget>[
      Card(
          child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text('Rekapitulasi & Jurnal Iuran',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    _periodDropdown(),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () => _createPdf(
                          transactions,
                          paid,
                          unpaid,
                          paidMonths,
                          calcGross,
                          fees,
                          net,
                          unpaidNominal,
                        ),
                        icon: const Icon(Icons.picture_as_pdf),
                        label: const Text('BUAT & BAGIKAN LAPORAN PDF'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text('${dusunNames[dusun]} - ${rwList.join(', ')}',
                        style: const TextStyle(
                            fontSize: 12, color: Colors.black54)),
                    const Divider(height: 22),
                    _recapRow('Pelanggan aktif', active.length.toString()),
                    _recapRow('Sudah membayar bulan ini', paid.length.toString()),
                    _recapRow(
                        'Belum membayar bulan ini', unpaid.length.toString()),
                    _recapRow('Total bulan iuran diterima',
                        '$paidMonths bln ($currentPeriodMonths berjalan, $arrearsPaidMonths piutang)'),
                    _recapRow('Penerimaan bruto', rupiah(calcGross)),
                    _recapRow(
                        'Fee penagih (${rupiah(fee)} / iuran)', rupiah(fees)),
                    _recapRow('Setoran bersih ke bendahara', rupiah(net),
                        bold: true),
                    _recapRow('Piutang bulan berjalan', rupiah(unpaidNominal)),
                    _recapRow('Estimasi tunggakan sebelum bulan ini',
                        rupiah(totalArrears)),
                  ]))),
      Card(
          child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('DAFTAR SUDAH MEMBAYAR (${paid.length})',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: Colors.green)),
                    if (paid.isEmpty)
                      const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Text('Belum ada pelanggan yang lunas.')),
                    ...paid.map<Widget>((Map<String, dynamic> c) {
                      final Map<String, dynamic> r =
                          record(_asString(c['id']), currentFilterKey)!;
                      return ListTile(
                          dense: false,
                          isThreeLine: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.check_circle,
                              color: Colors.green),
                          title: Text(_asString(c['name'])),
                          subtitle: Text(
                              '${c['id']} - ${c['rw']} / ${c['rt']} - ${_asString(r['method'], fallback: 'Tunai')}'),
                          trailing: IconButton(
                            tooltip: 'Kwitansi',
                            icon: const Icon(Icons.receipt,
                                color: Color(0xff0369a1)),
                            onPressed: () => _openReceiptPicker(c,
                                preferredKey: currentFilterKey),
                          ));
                    }),
                  ]))),
      Card(
          child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('DAFTAR BELUM MEMBAYAR (${unpaid.length})',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: Colors.red)),
                    if (unpaid.isEmpty)
                      const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Text('Semua pelanggan aktif sudah lunas.')),
                    ...unpaid.map<Widget>((Map<String, dynamic> c) => ListTile(
                        dense: false,
                        isThreeLine: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.pending_actions,
                            color: Colors.red),
                        title: Text(_asString(c['name'])),
                        subtitle: Text('${c['id']} - ${c['rw']} / ${c['rt']}'),
                        trailing: Text(rupiah(tarif)))),
                  ]))),
      Card(
          child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('RINCIAN PEMBAYARAN PIUTANG (${arrearsTx.length})',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: Colors.deepOrange)),
                    if (arrearsTx.isEmpty)
                      const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Text(
                              'Tidak ada pembayaran piutang pada periode ini.')),
                    ...arrearsTx.map<Widget>((Map<String, dynamic> c) =>
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          leading: const Icon(Icons.history,
                              color: Colors.deepOrange),
                          title: Text(_asString(c['name'])),
                          subtitle: Text(
                              'Piutang bulan ${periodLabel(_asString(c['period']))} • ${c['method']}'),
                          trailing: Text(rupiah(tarif),
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600)),
                        )),
                  ]))),
      Card(
          child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                        'Penerimaan pada periode ini (${transactions.length})',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 16)),
                    if (transactions.isEmpty)
                      const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Text('Belum ada pembayaran tercatat.')),
                    ...transactions.map<Widget>((Map<String, dynamic> c) =>
                        ListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: false,
                            isThreeLine: true,
                            title: Text(_asString(c['name'])),
                            subtitle: Text(
                                '${periodLabel(_asString(c['period']))} - ${c['method']} (${c['paymentType'] == 'arrears' ? 'Piutang' : 'Berjalan'})'),
                            trailing: Text(rupiah(tarif)))),
                  ]))),
      const SizedBox(height: 6),
    ]);
  }

  Widget _recapRow(String label, String value, {bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(label,
                softWrap: true,
                style: TextStyle(
                    fontSize: 12,
                    height: 1.3,
                    fontWeight: bold ? FontWeight.bold : FontWeight.normal,
                    color: Colors.black87)),
            const SizedBox(height: 2),
            Text(value,
                softWrap: true,
                style: TextStyle(
                    fontSize: 13,
                    height: 1.3,
                    fontWeight: bold ? FontWeight.bold : FontWeight.w600,
                    color: bold ? const Color(0xff047857) : Colors.black87))
          ]));

  Future<void> _createPdf(
    List<Map<String, dynamic>> tx,
    List<Map<String, dynamic>> paid,
    List<Map<String, dynamic>> unpaid,
    int paidMonths,
    int gross,
    int fees,
    int net,
    int unpaidNominal,
  ) async {
    final pw.Document doc = pw.Document();
    final String reportId =
        'BUMDES-${dusun.toUpperCase()}-${periodKey(year, month)}-${DateTime.now().millisecondsSinceEpoch}';
    final String qrPayload =
        'LAPORAN IURAN SAMPAH|$reportId|BUMDes Pundung Wangi|${dusunNames[dusun]}|RW ${rwList.join(', ')}|Periode ${months[month - 1]} $year|Petugas $officer|Lunas ${paid.length}|Belum ${unpaid.length}|Bruto $gross|Fee $fees|Bersih $net|Piutang $unpaidNominal';

    pw.Widget sectionTitle(String title, PdfColor accent) => pw.Container(
          width: double.infinity,
          margin: const pw.EdgeInsets.only(top: 12, bottom: 6),
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: pw.BoxDecoration(
            color: PdfColor.fromHex('#f1f5f9'),
            border: pw.Border(left: pw.BorderSide(color: accent, width: 3)),
          ),
          child: pw.Text(title,
              style: pw.TextStyle(
                  fontWeight: pw.FontWeight.bold, fontSize: 10, color: accent)),
        );

    doc.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(26),
        footer: (pw.Context ctx) => pw.Container(
              alignment: pw.Alignment.centerRight,
              margin: const pw.EdgeInsets.only(top: 8),
              child: pw.Text(
                  'BUMDes Pundung Wangi - Halaman ${ctx.pageNumber} dari ${ctx.pagesCount}',
                  style: const pw.TextStyle(
                      fontSize: 8, color: PdfColors.grey600)),
            ),
        build: (pw.Context ctx) => <pw.Widget>[
              pw.Container(
                  width: double.infinity,
                  color: PdfColor.fromHex('#065f46'),
                  padding: const pw.EdgeInsets.all(12),
                  child: pw.Column(children: <pw.Widget>[
                    pw.Text('BADAN USAHA MILIK DESA (BUMDes) PUNDUNG WANGI',
                        style: const pw.TextStyle(
                            color: PdfColors.amber,
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 11)),
                    pw.SizedBox(height: 3),
                    pw.Text('UNIT LAYANAN SAMPAH DESA KEPUNDUNGAN',
                        style: const pw.TextStyle(
                            color: PdfColors.white,
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 13)),
                    pw.Text(
                        'Kecamatan Srono, Kabupaten Banyuwangi - Jawa Timur',
                        style: const pw.TextStyle(
                            color: PdfColors.white, fontSize: 9)),
                  ])),
              pw.SizedBox(height: 12),
              pw.Center(
                  child: pw.Text('LAPORAN REKAPITULASI & JURNAL IURAN SAMPAH',
                      style: const pw.TextStyle(
                          fontWeight: pw.FontWeight.bold, fontSize: 12))),
              pw.SizedBox(height: 8),
              pw.Container(
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey300),
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: <pw.Widget>[
                      pw.Text(
                          'Periode Laporan : ${months[month - 1]} $year   |   Wilayah : ${dusunNames[dusun]} (${rwList.join(', ')})',
                          style: const pw.TextStyle(fontSize: 9)),
                      pw.SizedBox(height: 2),
                      pw.Text(
                          'Petugas Penagih : $officer   |   Tanggal Cetak : ${DateTime.now().day}-${DateTime.now().month}-${DateTime.now().year}',
                          style: const pw.TextStyle(fontSize: 9)),
                      pw.SizedBox(height: 2),
                      pw.Text('ID Laporan : $reportId',
                          style: const pw.TextStyle(
                              fontSize: 8, color: PdfColors.grey700)),
                    ]),
              ),
              sectionTitle('I. DAFTAR PENERIMAAN PEMBAYARAN (${tx.length})',
                  PdfColor.fromHex('#065f46')),
              if (tx.isEmpty)
                pw.Text('Tidak ada penerimaan pembayaran pada periode ini.',
                    style: const pw.TextStyle(fontSize: 9))
              else
                pw.TableHelper.fromTextArray(
                    headerStyle: const pw.TextStyle(
                        fontWeight: pw.FontWeight.bold,
                        fontSize: 8.5,
                        color: PdfColors.white),
                    headerDecoration:
                        pw.BoxDecoration(color: PdfColor.fromHex('#065f46')),
                    cellStyle: const pw.TextStyle(fontSize: 8.5),
                    cellPadding: const pw.EdgeInsets.symmetric(
                        horizontal: 5, vertical: 4),
                    headers: const <String>[
                      'No',
                      'Nama Pelanggan',
                      'RW / RT',
                      'Bulan Iuran',
                      'Jenis',
                      'Metode',
                      'Nominal',
                    ],
                    data: tx
                        .asMap()
                        .entries
                        .map<List<dynamic>>((MapEntry<int, Map<String, dynamic>> e) =>
                            <dynamic>[
                              '${e.key + 1}',
                              e.value['name'],
                              '${e.value['rw']} / ${e.value['rt']}',
                              periodLabel(_asString(e.value['period'])),
                              e.value['paymentType'] == 'arrears'
                                  ? 'Piutang'
                                  : 'Berjalan',
                              e.value['method'],
                              rupiah(tarif),
                            ])
                        .toList()),
              sectionTitle(
                  'II. DAFTAR PELANGGAN SUDAH MEMBAYAR (${paid.length})',
                  PdfColors.green800),
              if (paid.isEmpty)
                pw.Text('Belum ada pelanggan yang lunas pada periode ini.',
                    style: const pw.TextStyle(fontSize: 9))
              else
                pw.TableHelper.fromTextArray(
                    headerStyle: const pw.TextStyle(
                        fontWeight: pw.FontWeight.bold,
                        fontSize: 8.5,
                        color: PdfColors.white),
                    headerDecoration:
                        const pw.BoxDecoration(color: PdfColors.green800),
                    cellStyle: const pw.TextStyle(fontSize: 8.5),
                    cellPadding: const pw.EdgeInsets.symmetric(
                        horizontal: 5, vertical: 4),
                    headers: const <String>[
                      'No',
                      'Nama Pelanggan',
                      'ID',
                      'RW / RT',
                      'Status',
                    ],
                    data: paid
                        .asMap()
                        .entries
                        .map<List<dynamic>>((MapEntry<int, Map<String, dynamic>> e) =>
                            <dynamic>[
                              '${e.key + 1}',
                              e.value['name'],
                              e.value['id'],
                              '${e.value['rw']} / ${e.value['rt']}',
                              'LUNAS',
                            ])
                        .toList()),
              sectionTitle(
                  'III. DAFTAR PELANGGAN BELUM MEMBAYAR (${unpaid.length})',
                  PdfColors.red800),
              if (unpaid.isEmpty)
                pw.Text('Semua pelanggan aktif sudah lunas.',
                    style: const pw.TextStyle(fontSize: 9))
              else
                pw.TableHelper.fromTextArray(
                    headerStyle: const pw.TextStyle(
                        fontWeight: pw.FontWeight.bold,
                        fontSize: 8.5,
                        color: PdfColors.white),
                    headerDecoration:
                        const pw.BoxDecoration(color: PdfColors.red800),
                    cellStyle: const pw.TextStyle(fontSize: 8.5),
                    cellPadding: const pw.EdgeInsets.symmetric(
                        horizontal: 5, vertical: 4),
                    headers: const <String>[
                      'No',
                      'Nama Pelanggan',
                      'ID',
                      'RW / RT',
                      'Tagihan',
                    ],
                    data: unpaid
                        .asMap()
                        .entries
                        .map<List<dynamic>>((MapEntry<int, Map<String, dynamic>> e) =>
                            <dynamic>[
                              '${e.key + 1}',
                              e.value['name'],
                              e.value['id'],
                              '${e.value['rw']} / ${e.value['rt']}',
                              rupiah(tarif),
                            ])
                        .toList()),
              pw.SizedBox(height: 18),
              pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: <pw.Widget>[
                    pw.Expanded(
                        child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: <pw.Widget>[
                          pw.Text('TANDA TANGAN DIGITAL',
                              style: const pw.TextStyle(
                                  fontWeight: pw.FontWeight.bold, fontSize: 9)),
                          pw.SizedBox(height: 3),
                          pw.Text('Petugas penagih wilayah',
                              style: const pw.TextStyle(fontSize: 9)),
                          pw.SizedBox(height: 34),
                          pw.Text(officer,
                              style: const pw.TextStyle(
                                  fontWeight: pw.FontWeight.bold,
                                  fontSize: 10)),
                          pw.Text('ID: $reportId',
                              style: const pw.TextStyle(
                                  fontSize: 7.5, color: PdfColors.grey700)),
                        ])),
                    pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.end,
                        children: <pw.Widget>[
                          pw.BarcodeWidget(
                              barcode: pw.Barcode.qrCode(),
                              data: qrPayload,
                              width: 85,
                              height: 85),
                          pw.SizedBox(height: 3),
                          pw.Text('Verifikasi Digital BUMDes',
                              style: const pw.TextStyle(
                                  fontSize: 7, color: PdfColors.grey700)),
                        ]),
                  ]),
              pw.SizedBox(height: 14),
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  color: PdfColor.fromHex('#f8fafc'),
                  border: pw.Border.all(color: PdfColor.fromHex('#065f46')),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: <pw.Widget>[
                    pw.Text('RINGKASAN SETORAN & POTONGAN FEE PENAGIH',
                        style: pw.TextStyle(
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 9.5,
                            color: PdfColor.fromHex('#065f46'))),
                    pw.Divider(color: PdfColors.grey400, height: 10),
                    pw.Text(
                        'Jumlah Iuran Diterima : $paidMonths bulan x ${rupiah(tarif)}',
                        style: const pw.TextStyle(fontSize: 9)),
                    pw.SizedBox(height: 3),
                    pw.Text('Penerimaan Bruto : ${rupiah(gross)}',
                        style: const pw.TextStyle(fontSize: 9)),
                    pw.SizedBox(height: 3),
                    pw.Text(
                        'Potongan Fee Penagih ($paidMonths x ${rupiah(fee)}) : - ${rupiah(fees)}',
                        style: const pw.TextStyle(
                            fontSize: 9, color: PdfColors.red800)),
                    pw.Divider(color: PdfColors.grey400, height: 10),
                    pw.Text('Setoran Bersih ke Bendahara : ${rupiah(net)}',
                        style: pw.TextStyle(
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 10.5,
                            color: PdfColor.fromHex('#065f46'))),
                    pw.SizedBox(height: 6),
                    pw.Text(
                        'Piutang Bulan Berjalan (${unpaid.length} plg) : ${rupiah(unpaidNominal)}',
                        style: const pw.TextStyle(
                            fontSize: 8.5, color: PdfColors.grey800)),
                    pw.SizedBox(height: 2),
                    pw.Text(
                        'Estimasi Tunggakan Sebelumnya : ${rupiah(totalArrears)}',
                        style: const pw.TextStyle(
                            fontSize: 8.5, color: PdfColors.grey800)),
                  ],
                ),
              ),
            ]));
    await Printing.sharePdf(
        bytes: await doc.save(),
        filename: 'Rekap_Iuran_Sampah_${dusun}_${periodKey(year, month)}.pdf');
  }

  Widget _settingsTab() => ListView(padding: const EdgeInsets.all(10), children: <Widget>[
        Card(
            child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          const Text('Daftar Akun & Wilayah Petugas',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 16)),
                          FilledButton.tonalIcon(
                            onPressed: _openRegisterAccountDialog,
                            icon: const Icon(Icons.person_add, size: 18),
                            label: const Text('Tambah Akun'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      const Text(
                          'Username unik per wilayah (dusun + RW/RT). Akun lama tetap tersimpan dan bisa diganti.',
                          style: TextStyle(fontSize: 12, color: Colors.black54)),
                      const SizedBox(height: 8),
                      ...accounts.map<Widget>((Map<String, dynamic> acc) {
                        final String id = _asString(acc['id']);
                        final bool isCurrent = id == activeAccountId;
                        final String dLabel =
                            dusunNames[_asString(acc['dusun'])] ??
                                _asString(acc['dusun']);
                        final String rws = _asStringList(acc['rws']).join(', ');
                        final String rt = _asString(acc['rt']);
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                              isCurrent
                                  ? Icons.verified_user
                                  : Icons.account_circle_outlined,
                              color: isCurrent
                                  ? const Color(0xff047857)
                                  : Colors.grey),
                          title: Text(
                              '${_asString(acc['officer'])} (@${_asString(acc['username'])})'),
                          subtitle: Text(
                              '$dLabel • $rws${rt.isNotEmpty ? ' / $rt' : ''}'),
                          trailing: isCurrent
                              ? _pill('AKTIF', const Color(0xff047857))
                              : OutlinedButton(
                                  onPressed: () async {
                                    _applyAccountToState(acc);
                                    _loadAccountData(activeAccountId);
                                    await prefs!.setString(
                                        'activeAccountId', activeAccountId);
                                    setState(() {});
                                    toast('Beralih ke akun @$username.');
                                  },
                                  child: const Text('Pakai'),
                                ),
                        );
                      }),
                    ]))),
        Card(
            child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Text('Periode Mulai Penagihan',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 16)),
                      const Text(
                          'Bulan sebelum periode ini tidak dihitung sebagai tagihan/piutang.',
                          style:
                              TextStyle(fontSize: 12, color: Colors.black54)),
                      const SizedBox(height: 10),
                      Row(children: <Widget>[
                        Expanded(
                            child: DropdownButtonFormField<int>(
                                initialValue: billingStart,
                                decoration: const InputDecoration(
                                    labelText: 'Mulai bulan'),
                                items: List<DropdownMenuItem<int>>.generate(
                                    12,
                                    (int i) => DropdownMenuItem<int>(
                                        value: i, child: Text(months[i]))),
                                onChanged: (int? v) async {
                                  if (v != null) {
                                    setState(() => billingStart = v);
                                    await prefs!.setInt('billingStart', v);
                                  }
                                })),
                        const SizedBox(width: 8),
                        SizedBox(
                            width: 110,
                            child: DropdownButtonFormField<int>(
                                initialValue: billingStartYear,
                                decoration:
                                    const InputDecoration(labelText: 'Tahun'),
                                items: List<int>.generate(7,
                                        (int i) => DateTime.now().year - 3 + i)
                                    .map<DropdownMenuItem<int>>((int y) =>
                                        DropdownMenuItem<int>(
                                            value: y, child: Text('$y')))
                                    .toList(),
                                onChanged: (int? v) async {
                                  if (v != null) {
                                    setState(() => billingStartYear = v);
                                    await prefs!.setInt('billingStartYear', v);
                                  }
                                })),
                      ]),
                    ]))),
        Card(
            child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Text('Berhenti Layanan Pelanggan',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 16)),
                      Text(
                          '${stopped.length} pelanggan memiliki catatan berhenti layanan.'),
                      const SizedBox(height: 8),
                      FilledButton.tonalIcon(
                          onPressed: _stopService,
                          icon: const Icon(Icons.pause_circle),
                          label: const Text('Kelola pelanggan berhenti')),
                    ]))),
        Card(
            child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Text('Cadangan & Pemulihan Data',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 16)),
                      const Text(
                          'Simpan cadangan JSON secara berkala atau pulihkan dari cadangan sebelumnya.',
                          style: TextStyle(fontSize: 12)),
                      const SizedBox(height: 8),
                      Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
                        OutlinedButton.icon(
                            onPressed: _backup,
                            icon: const Icon(Icons.backup),
                            label: const Text('Cadangan JSON')),
                        OutlinedButton.icon(
                            onPressed: _restoreBackup,
                            icon: const Icon(Icons.restore),
                            label: const Text('Pulihkan JSON')),
                      ]),
                    ]))),
        const SizedBox(height: 8),
        const Center(
            child: Text('Penagihan Iuran Sampah - BUMDes Pundung Wangi',
                style: TextStyle(fontSize: 11, color: Colors.black45))),
      ]);

  Future<void> _stopService() async {
    String selectedId = '';
    final TextEditingController pin = TextEditingController(),
        reason = TextEditingController();
    await showDialog<void>(
        context: context,
        builder: (BuildContext ctx) => StatefulBuilder(
            builder: (BuildContext ctx, StateSetter setD) => AlertDialog(
                    title: const Text('Berhenti Layanan'),
                    content: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          DropdownButtonFormField<String>(
                              isExpanded: true,
                              decoration:
                                  const InputDecoration(labelText: 'Pelanggan'),
                              items: areaCustomers
                                  .map<DropdownMenuItem<String>>(
                                      (Map<String, dynamic> c) {
                                final bool isOff =
                                    stopped.containsKey(c['id']);
                                return DropdownMenuItem<String>(
                                    value: _asString(c['id']),
                                    child: Text(
                                        '${c['name']} (${c['id']})${isOff ? ' [NONAKTIF]' : ''}',
                                        overflow: TextOverflow.ellipsis));
                              }).toList(),
                              onChanged: (String? v) =>
                                  setD(() => selectedId = v ?? '')),
                          const SizedBox(height: 8),
                          TextField(
                              controller: reason,
                              decoration: const InputDecoration(
                                  labelText: 'Alasan berhenti')),
                          const SizedBox(height: 8),
                          TextField(
                              controller: pin,
                              obscureText: true,
                              decoration:
                                  const InputDecoration(labelText: 'PIN Admin')),
                        ]),
                    actions: <Widget>[
                      TextButton(
                          onPressed: () async {
                            if (pin.text != securityPin) {
                              toast('PIN admin salah.');
                              return;
                            }
                            if (selectedId.isEmpty ||
                                !stopped.containsKey(selectedId)) {
                              toast('Pilih pelanggan yang sedang nonaktif.');
                              return;
                            }
                            stopped.remove(selectedId);
                            await _save();
                            if (ctx.mounted) Navigator.pop(ctx);
                            setState(() {});
                            toast('Layanan pelanggan diaktifkan kembali.');
                          },
                          child: const Text('Aktifkan kembali')),
                      TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Batal')),
                      FilledButton(
                          onPressed: () async {
                            if (pin.text != securityPin) {
                              toast('PIN admin salah.');
                              return;
                            }
                            if (selectedId.isEmpty) {
                              toast('Pilih pelanggan.');
                              return;
                            }
                            stopped[selectedId] = <String, dynamic>{
                              'stoppedFrom': periodKey(year, month),
                              'reason': reason.text,
                              'date': DateTime.now().toIso8601String(),
                            };
                            await _save();
                            if (ctx.mounted) Navigator.pop(ctx);
                            setState(() {});
                            toast('Layanan pelanggan dinonaktifkan.');
                          },
                          child: const Text('Nonaktifkan'))
                    ])));
    pin.dispose();
    reason.dispose();
  }

  Future<void> _backup() async {
    final String data = jsonEncode(<String, dynamic>{
      'activeAccountId': activeAccountId,
      'accounts': accounts,
      'ledger': ledger,
      'stopped': stopped,
      'customMembers': customMembers,
      'customerEdits': customerEdits,
      'deletedCustomers': deletedCustomers,
      'createdAt': DateTime.now().toIso8601String(),
    });
    await showDialog<void>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
                title: const Text('Cadangan Data JSON'),
                content: SizedBox(
                    width: 400,
                    child: SingleChildScrollView(
                        child: SelectableText(data,
                            style: const TextStyle(fontSize: 10)))),
                actions: <Widget>[
                  TextButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: data));
                        toast('Data cadangan disalin ke clipboard.');
                      },
                      icon: const Icon(Icons.copy),
                      label: const Text('Salin')),
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Tutup'))
                ]));
  }

  Future<void> _restoreBackup() async {
    final TextEditingController input = TextEditingController();
    await showDialog<void>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
                title: const Text('Pulihkan Data JSON'),
                content: TextField(
                    controller: input,
                    maxLines: 6,
                    decoration: const InputDecoration(
                        hintText: 'Tempel (paste) teks JSON cadangan di sini')),
                actions: <Widget>[
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Batal')),
                  FilledButton(
                      onPressed: () async {
                        try {
                          final Map<String, dynamic> decoded =
                              _asMap(jsonDecode(input.text.trim()));
                          if (decoded['accounts'] is List) {
                            accounts = _asMapList(decoded['accounts']);
                            await _saveAccounts();
                          }
                          if (decoded.containsKey('ledger')) {
                            ledger = _asMap(decoded['ledger']);
                          }
                          if (decoded.containsKey('stopped')) {
                            stopped = _asMap(decoded['stopped']);
                          }
                          if (decoded.containsKey('customMembers')) {
                            customMembers = _asMap(decoded['customMembers']);
                          }
                          if (decoded.containsKey('customerEdits')) {
                            customerEdits = _asMap(decoded['customerEdits']);
                          }
                          if (decoded.containsKey('deletedCustomers')) {
                            deletedCustomers =
                                _asMap(decoded['deletedCustomers']);
                          }
                          await _save();
                          if (ctx.mounted) Navigator.pop(ctx);
                          setState(() {});
                          toast('Data cadangan berhasil dipulihkan.');
                        } catch (_) {
                          toast('Format JSON tidak valid.');
                        }
                      },
                      child: const Text('Pulihkan'))
                ]));
    input.dispose();
  }

  Future<void> _resetDevice() async {
    final TextEditingController pin = TextEditingController();
    await showDialog<void>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
                title: const Text('Reset Pengaturan Perangkat'),
                content: TextField(
                    controller: pin,
                    obscureText: true,
                    decoration:
                        const InputDecoration(labelText: 'PIN sekuriti')),
                actions: <Widget>[
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Batal')),
                  FilledButton(
                      onPressed: () async {
                        if (pin.text != securityPin) {
                          toast('PIN sekuriti salah.');
                          return;
                        }
                        await prefs!.setBool('configured', false);
                        await prefs!.setBool('loggedIn', false);
                        setState(() => configured = false);
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      child: const Text('Reset'))
                ]));
    pin.dispose();
  }
}

class LoginPage extends StatefulWidget {
  final List<Map<String, dynamic>> accounts;
  final Future<void> Function(String, String, String?) onLogin;
  final Future<void> Function() onRegister;
  final Future<void> Function() onReset;
  const LoginPage({
    super.key,
    required this.accounts,
    required this.onLogin,
    required this.onRegister,
    required this.onReset,
  });
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final TextEditingController u = TextEditingController();
  final TextEditingController p = TextEditingController();
  String? selectedAccountId;
  bool show = false;

  @override
  void initState() {
    super.initState();
    if (widget.accounts.isNotEmpty) {
      selectedAccountId = _asString(widget.accounts.first['id']);
      u.text = _asString(widget.accounts.first['username']);
    }
  }

  @override
  void dispose() {
    u.dispose();
    p.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      body: Container(
          decoration: const BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[Color(0xff065f46), Color(0xff0f766e)])),
          child: SafeArea(
              child: Center(
                  child: SingleChildScrollView(
                      padding: const EdgeInsets.all(22),
                      child: Column(children: <Widget>[
                        Image.asset('assets/app_logo.png',
                            width: 120, height: 120),
                        const SizedBox(height: 14),
                        const Text('BUMDes PUNDUNG WANGI',
                            style: TextStyle(
                                color: Color(0xffffd54f),
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.2)),
                        const Text('UNIT LAYANAN SAMPAH\nDESA KEPUNDUNGAN',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 18)),
                        const SizedBox(height: 28),
                        Card(
                            child: Padding(
                                padding: const EdgeInsets.all(22),
                                child: Column(children: <Widget>[
                                  const Text('Login Petugas Penagih',
                                      style: TextStyle(
                                          fontSize: 19,
                                          fontWeight: FontWeight.bold)),
                                  if (widget.accounts.isNotEmpty) ...<Widget>[
                                    const SizedBox(height: 14),
                                    DropdownButtonFormField<String>(
                                      initialValue: selectedAccountId,
                                      isExpanded: true,
                                      decoration: const InputDecoration(
                                          labelText:
                                              'Akun Tersimpan (Per Wilayah)',
                                          prefixIcon: Icon(Icons.map_outlined)),
                                      items: widget.accounts
                                          .map<DropdownMenuItem<String>>(
                                              (Map<String, dynamic> acc) {
                                        final String id = _asString(acc['id']);
                                        final String dLabel = dusunNames[
                                                _asString(acc['dusun'])] ??
                                            _asString(acc['dusun']);
                                        final String rws =
                                            _asStringList(acc['rws']).join(', ');
                                        final String rt = _asString(acc['rt']);
                                        return DropdownMenuItem<String>(
                                          value: id,
                                          child: Text(
                                            '${_asString(acc['username'])} • $dLabel ($rws${rt.isNotEmpty ? ' / $rt' : ''})',
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        );
                                      }).toList(),
                                      onChanged: (String? v) {
                                        setState(() => selectedAccountId = v);
                                        final Map<String, dynamic> acc =
                                            widget.accounts.firstWhere(
                                          (Map<String, dynamic> a) =>
                                              _asString(a['id']) == v,
                                          orElse: () => <String, dynamic>{},
                                        );
                                        if (acc.isNotEmpty) {
                                          u.text = _asString(acc['username']);
                                        }
                                      },
                                    ),
                                  ],
                                  const SizedBox(height: 12),
                                  TextField(
                                      controller: u,
                                      decoration: const InputDecoration(
                                          labelText: 'Username / ID Petugas',
                                          prefixIcon: Icon(Icons.person))),
                                  const SizedBox(height: 12),
                                  TextField(
                                      controller: p,
                                      obscureText: !show,
                                      decoration: InputDecoration(
                                          labelText: 'Kata sandi',
                                          prefixIcon: const Icon(Icons.lock),
                                          suffixIcon: IconButton(
                                              onPressed: () =>
                                                  setState(() => show = !show),
                                              icon: Icon(show
                                                  ? Icons.visibility_off
                                                  : Icons.visibility)))),
                                  const SizedBox(height: 18),
                                  SizedBox(
                                      width: double.infinity,
                                      child: FilledButton(
                                          onPressed: () => widget.onLogin(
                                              u.text, p.text, selectedAccountId),
                                          child: const Text('MASUK'))),
                                  const SizedBox(height: 8),
                                  SizedBox(
                                      width: double.infinity,
                                      child: OutlinedButton.icon(
                                          onPressed: widget.onRegister,
                                          icon: const Icon(Icons.person_add),
                                          label: const Text(
                                              'Daftarkan Akun Wilayah Baru'))),
                                  const SizedBox(height: 10),
                                  const Text(
                                      'Login awal: petugas - Sandi: 123456',
                                      style: TextStyle(
                                          fontSize: 11, color: Colors.black54)),
                                  TextButton(
                                      onPressed: widget.onReset,
                                      child: const Text(
                                          'Reset Pengaturan Akun & Wilayah',
                                          style: TextStyle(color: Colors.red))),
                                ]))),
                        const SizedBox(height: 12),
                        const Text('Kecamatan Srono, Kabupaten Banyuwangi',
                            style:
                                TextStyle(color: Colors.white70, fontSize: 12)),
                      ]))))));
}

class SetupPage extends StatefulWidget {
  final Future<void> Function(String, String, String, String, List<String>)
      onSave;
  const SetupPage({super.key, required this.onSave});
  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  final TextEditingController n =
      TextEditingController(text: 'Petugas Lapangan');
  final TextEditingController u = TextEditingController(text: 'petugas');
  final TextEditingController p = TextEditingController(text: '123456');
  String area = 'kepundungan';
  final Set<String> selected = <String>{'RW 01'};

  @override
  void dispose() {
    n.dispose();
    u.dispose();
    p.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(20), children: <Widget>[
        Center(
            child: Image.asset('assets/app_logo.png', width: 100, height: 100)),
        const Text('Pengaturan Awal Petugas',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
        const Text('Tentukan akun dan wilayah penagihan perangkat ini.',
            textAlign: TextAlign.center),
        const SizedBox(height: 20),
        TextField(
            controller: n,
            decoration: const InputDecoration(labelText: 'Nama petugas')),
        const SizedBox(height: 10),
        TextField(
            controller: u,
            decoration: const InputDecoration(labelText: 'Username')),
        const SizedBox(height: 10),
        TextField(
            controller: p,
            decoration: const InputDecoration(labelText: 'Password')),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
            initialValue: area,
            decoration: const InputDecoration(labelText: 'Dusun'),
            items: dusunNames.entries
                .map<DropdownMenuItem<String>>((MapEntry<String, String> e) =>
                    DropdownMenuItem<String>(
                        value: e.key, child: Text(e.value)))
                .toList(),
            onChanged: (String? v) => setState(() {
                  area = v ?? area;
                  selected.clear();
                  selected.add(dusunRws[area]!.first);
                })),
        const SizedBox(height: 10),
        const Text('Pilih RW tugas (multi-RW)',
            style: TextStyle(fontWeight: FontWeight.bold)),
        ...dusunRws[area]!.map<Widget>((String r) => CheckboxListTile(
            dense: false,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(r, softWrap: true),
            value: selected.contains(r),
            onChanged: (bool? v) => setState(
                () => v == true ? selected.add(r) : selected.remove(r)))),
        const SizedBox(height: 16),
        FilledButton.icon(
            onPressed: () =>
                widget.onSave(n.text, u.text, p.text, area, selected.toList()),
            icon: const Icon(Icons.save),
            label: const Text('SIMPAN PENGATURAN & MASUK')),
      ])));
}
