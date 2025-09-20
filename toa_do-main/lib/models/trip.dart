import 'package:google_maps_flutter/google_maps_flutter.dart';

class Trip {
  final String vehicleId;
  final LatLng startLocation;
  final String startLocationAddress;
  final LatLng endLocation;
  final String endLocationAddress;
  String destinationName;

  List<LatLng> routePoints;
  List<LatLng> waypoints;
  int currentWaypointIndex;
  bool isOnReturnJourney;
  bool isAutomaticMode;

  String distanceText;
  String durationText;
  int distanceValue;
  int durationValue;
  final DateTime startTime;

  List<LatLng> traveledRoutePoints;

  Trip({
    required this.vehicleId,
    required this.startLocation,
    required this.startLocationAddress,
    required this.endLocation,
    required this.endLocationAddress,
    required this.destinationName,
    required this.routePoints,
    required this.waypoints,
    required this.isAutomaticMode,
    required this.distanceText,
    required this.durationText,
    required this.distanceValue,
    required this.durationValue,
    required this.startTime,
    this.currentWaypointIndex = 1,
    this.isOnReturnJourney = false,
    this.traveledRoutePoints = const [],
  });
}