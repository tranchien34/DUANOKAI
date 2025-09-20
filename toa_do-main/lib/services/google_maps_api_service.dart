import 'dart:convert';
import 'package:geocoding/geocoding.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;

const String googleApiKey = 'AIzaSyBZvoWYwyeOmhAjoX5xuXcas6RIL79dbJQ';

class GoogleMapsApiService {

  Future<String> getAddressFromLatLng(LatLng position) async {
    try {
      List<Placemark> placemarks = await placemarkFromCoordinates(
        position.latitude,
        position.longitude,
        localeIdentifier: "vi_VN",
      );

      if (placemarks.isNotEmpty) {
        final p = placemarks.first;
        final addressParts = [
          p.street,
          p.subLocality,
          p.subAdministrativeArea,
          p.administrativeArea
        ];
        return addressParts.where((part) => part != null && part.isNotEmpty).join(', ');
      } else {
        return 'Địa chỉ không xác định';
      }
    } catch (e) {
      print("Lỗi khi dùng gói geocoding: $e");
      return 'Địa chỉ không xác định';
    }
  }

  Future<List<Map<String, dynamic>>> getRoutes(LatLng start, LatLng end) async {
    final String url = 'https://maps.googleapis.com/maps/api/directions/json?origin=${start.latitude},${start.longitude}&destination=${end.latitude},${end.longitude}&key=$googleApiKey&alternatives=true';
    try {
      final res = await http.get(Uri.parse(url));
      if (res.statusCode != 200) return [];

      final data = jsonDecode(res.body);
      List<Map<String, dynamic>> routes = [];
      if (data['status'] == 'OK' && (data['routes'] as List).isNotEmpty) {
        for (var routeData in data['routes']) {
          final leg = routeData['legs'][0];
          final overview = routeData['overview_polyline']['points'] as String?;
          if (overview != null && overview.isNotEmpty) {
            routes.add({
              'points': _decodePolyline(overview),
              'distance': leg['distance']['text'],
              'duration': leg['duration']['text'],
              'distance_value': leg['distance']['value'] as int,
              'duration_value': leg['duration']['value'] as int,
            });
          }
        }
        routes.sort((a, b) => (a['distance_value'] as int).compareTo(b['distance_value'] as int));
      }
      return routes;
    } catch (_) {
      return [];
    }
  }

  List<LatLng> _decodePolyline(String encoded) {
    List<LatLng> poly = [];
    int index = 0, len = encoded.length, lat = 0, lng = 0;
    while (index < len) {
      int b, shift = 0, result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1F) << shift;
        shift += 5;
      } while (b >= 0x20);
      int dlat = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      lat += dlat;
      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1F) << shift;
        shift += 5;
      } while (b >= 0x20);
      int dlng = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      lng += dlng;
      poly.add(LatLng(lat / 1E5, lng / 1E5));
    }
    return poly;
  }
}