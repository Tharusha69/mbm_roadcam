import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const accentDark = <String, Color>{
  'green': Color(0xFF00E676),
  'blue': Color(0xFF3B82F6),
  'amber': Color(0xFFF59E0B),
  'red': Color(0xFFEF4444),
  'white': Color(0xFFFFFFFF),
};
const accentLight = <String, Color>{
  'green': Color(0xFF00A152),
  'blue': Color(0xFF2563EB),
  'amber': Color(0xFFB45309),
  'red': Color(0xFFDC2626),
  'white': Color(0xFF334155),
};

const devices = <String>['iPhone 14 Pro Max', 'iPhone 15 Pro', 'S24 Ultra', 'Pixel 9 Pro', 'OnePlus 12'];
const aspects = <String, double>{'9:16': 9 / 16, '3:4': 3 / 4, '1:1': 1, '4:3': 4 / 3, '16:9': 16 / 9};

class AppSettings extends ChangeNotifier {
  late SharedPreferences _p;

  String themeMode = 'system'; // system | dark | light
  String accent = 'green';
  String device = 'iPhone 14 Pro Max';
  String photoType = 'poster';
  String aspect = '9:16';
  int quality = 90;
  String resolution = 'ultra'; // high | ultra | max
  bool autoLocation = true;
  String road = '';
  String town = '';
  String province = '';
  bool autoTime = true;
  String manualTime = '12:00';
  bool autoDate = true;
  String manualDate = '';
  String route = '';
  bool grid = false;
  int timer = 0; // self-timer seconds: 0, 3, 5, 10

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    themeMode = _p.getString('themeMode') ?? themeMode;
    accent = _p.getString('accent') ?? accent;
    device = _p.getString('device') ?? device;
    photoType = _p.getString('photoType') ?? photoType;
    aspect = _p.getString('aspect') ?? aspect;
    quality = _p.getInt('quality') ?? quality;
    resolution = _p.getString('resolution') ?? resolution;
    autoLocation = _p.getBool('autoLocation') ?? autoLocation;
    road = _p.getString('road') ?? road;
    town = _p.getString('town') ?? town;
    province = _p.getString('province') ?? province;
    autoTime = _p.getBool('autoTime') ?? autoTime;
    manualTime = _p.getString('manualTime') ?? manualTime;
    autoDate = _p.getBool('autoDate') ?? autoDate;
    manualDate = _p.getString('manualDate') ?? manualDate;
    route = _p.getString('route') ?? route;
    grid = _p.getBool('grid') ?? grid;
    timer = _p.getInt('timer') ?? timer;
    if (!aspects.containsKey(aspect)) aspect = '9:16';
    if (!accentDark.containsKey(accent)) accent = 'green';
  }

  /// Change values inside [fn]; everything is saved and listeners are notified.
  void update(void Function() fn) {
    fn();
    _persist();
    notifyListeners();
  }

  void _persist() {
    _p.setString('themeMode', themeMode);
    _p.setString('accent', accent);
    _p.setString('device', device);
    _p.setString('photoType', photoType);
    _p.setString('aspect', aspect);
    _p.setInt('quality', quality);
    _p.setString('resolution', resolution);
    _p.setBool('autoLocation', autoLocation);
    _p.setString('road', road);
    _p.setString('town', town);
    _p.setString('province', province);
    _p.setBool('autoTime', autoTime);
    _p.setString('manualTime', manualTime);
    _p.setBool('autoDate', autoDate);
    _p.setString('manualDate', manualDate);
    _p.setString('route', route);
    _p.setBool('grid', grid);
    _p.setInt('timer', timer);
  }

  Color accentFor(Brightness b) => (b == Brightness.dark ? accentDark : accentLight)[accent] ?? accentDark['green']!;

  /// Colour printed on the photo stamp (always the bright one)
  Color get stampColor => accentDark[accent] ?? accentDark['green']!;

  double get aspectRatio => aspects[aspect] ?? 9 / 16;

  String get city => [town, province].where((e) => e.trim().isNotEmpty).join(', ');

  ThemeMode get mode => themeMode == 'dark' ? ThemeMode.dark : (themeMode == 'light' ? ThemeMode.light : ThemeMode.system);
}

final settings = AppSettings();
