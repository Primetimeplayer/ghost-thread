import 'dart:math' as math;

/// A six-character geohash represents a cell roughly one kilometre across.
abstract final class CoarsePlace {
  static const _alphabet = '0123456789bcdefghjkmnpqrstuvwxyz';
  static const key = 'geohash';

  static bool isValid(Object? value) =>
      value is String &&
      RegExp(r'^[0123456789bcdefghjkmnpqrstuvwxyz]{5,6}$').hasMatch(value);

  static String? encode(num latitude, num longitude) {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude.abs() > 90 ||
        longitude.abs() > 180) {
      return null;
    }
    var south = -90.0;
    var north = 90.0;
    var west = -180.0;
    var east = 180.0;
    var bits = 0;
    final hash = StringBuffer();
    for (var index = 0; index < 30; index++) {
      bits <<= 1;
      if (index.isEven) {
        final midpoint = (west + east) / 2;
        if (longitude >= midpoint) {
          bits |= 1;
          west = midpoint;
        } else {
          east = midpoint;
        }
      } else {
        final midpoint = (south + north) / 2;
        if (latitude >= midpoint) {
          bits |= 1;
          south = midpoint;
        } else {
          north = midpoint;
        }
      }
      if (index % 5 == 4) {
        hash.write(_alphabet[bits]);
        bits = 0;
      }
    }
    return hash.toString();
  }

  static double distanceKm(String a, String b) {
    final (aLat, aLon) = _center(a);
    final (bLat, bLon) = _center(b);
    final latitude = (aLat - bLat) * math.pi / 180;
    final longitude = (aLon - bLon) * math.pi / 180;
    final h =
        math.pow(math.sin(latitude / 2), 2) +
        math.cos(aLat * math.pi / 180) *
            math.cos(bLat * math.pi / 180) *
            math.pow(math.sin(longitude / 2), 2);
    return 12742 * math.asin(math.sqrt(h.clamp(0.0, 1.0)));
  }

  static (double, double) _center(String hash) {
    var latitude = 0.0;
    var longitude = 0.0;
    var halfLat = 90.0;
    var halfLon = 180.0;
    var useLongitude = true;
    for (final character in hash.split('')) {
      final bits = _alphabet.indexOf(character);
      for (var mask = 16; mask > 0; mask >>= 1) {
        final sign = bits & mask == 0 ? -1 : 1;
        if (useLongitude) {
          halfLon /= 2;
          longitude += sign * halfLon;
        } else {
          halfLat /= 2;
          latitude += sign * halfLat;
        }
        useLongitude = !useLongitude;
      }
    }
    return (latitude, longitude);
  }

  /// Removes the coordinates and accuracy used by v1, including on imports.
  static Map<String, dynamic> sanitize(Map<String, dynamic> context) {
    final result = Map<String, dynamic>.of(context);
    final latitude = result.remove('latitude');
    final longitude = result.remove('longitude');
    result.remove('locationAccuracyMeters');
    if (!isValid(result[key])) {
      result.remove(key);
      if (latitude is num && longitude is num) {
        final hash = encode(latitude, longitude);
        if (hash != null) result[key] = hash;
      }
    }
    return result;
  }
}
