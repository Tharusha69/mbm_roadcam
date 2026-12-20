class Photo {
  int id;
  String type; // poster | self
  String date; // yyyy-MM-dd
  String time; // 05:36 PM
  String road;
  String city;
  String coords;
  String route;
  String device;
  String original; // file name (inside the photos folder)
  String stamped; // file name
  int createdAt;

  Photo({
    required this.id,
    required this.type,
    required this.date,
    required this.time,
    required this.road,
    required this.city,
    required this.coords,
    required this.route,
    required this.device,
    required this.original,
    required this.stamped,
    required this.createdAt,
  });

  String get location => [road, city].where((e) => e.trim().isNotEmpty).join(', ');

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'date': date,
        'time': time,
        'road': road,
        'city': city,
        'coords': coords,
        'route': route,
        'device': device,
        'original': original,
        'stamped': stamped,
        'createdAt': createdAt,
      };

  factory Photo.fromJson(Map<String, dynamic> j) => Photo(
        id: (j['id'] as num).toInt(),
        type: (j['type'] ?? 'poster') as String,
        date: (j['date'] ?? '') as String,
        time: (j['time'] ?? '') as String,
        road: (j['road'] ?? '') as String,
        city: (j['city'] ?? '') as String,
        coords: (j['coords'] ?? '') as String,
        route: (j['route'] ?? '') as String,
        device: (j['device'] ?? '') as String,
        original: (j['original'] ?? '') as String,
        stamped: (j['stamped'] ?? '') as String,
        createdAt: ((j['createdAt'] ?? 0) as num).toInt(),
      );
}

class RouteItem {
  int id;
  String name;
  RouteItem(this.id, this.name);

  Map<String, dynamic> toJson() => {'id': id, 'name': name};
  factory RouteItem.fromJson(Map<String, dynamic> j) => RouteItem((j['id'] as num).toInt(), (j['name'] ?? '') as String);
}
