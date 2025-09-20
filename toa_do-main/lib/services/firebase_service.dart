import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/trip.dart';

class FirebaseService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Future<void> saveTrip(Trip trip, {required bool isReturnJourney}) async {
    if (trip.routePoints.isEmpty) return;

    final List<GeoPoint> routeAsGeoPoints = trip.routePoints.map((p) => GeoPoint(p.latitude, p.longitude)).toList();

    final tripData = {
      'vehicleId': trip.vehicleId,
      'destinationName': trip.destinationName,
      'startLocationAddress': trip.startLocationAddress,
      'endLocationAddress': trip.endLocationAddress,
      'startTime': Timestamp.fromDate(trip.startTime),
      'endTime': Timestamp.now(),
      'distanceText': trip.distanceText,
      'durationText': trip.durationText,
      'distanceValue': trip.distanceValue,
      'durationValue': trip.durationValue,
      'isAutomaticMode': trip.isAutomaticMode,
      'isReturnJourney': isReturnJourney,
      'startLocation': GeoPoint(trip.startLocation.latitude, trip.startLocation.longitude),
      'endLocation': GeoPoint(trip.endLocation.latitude, trip.endLocation.longitude),
      'routePoints': routeAsGeoPoints,
    };

    try {
      await _firestore.collection('trip_history').add(tripData);
      print('✅ Đã lưu thành công lịch sử chuyến đi của xe ${trip.vehicleId} lên Firestore!');
    } catch (e) {
      print('❌ Lỗi khi lưu lịch sử chuyến đi: $e');
      rethrow;
    }
  }
}