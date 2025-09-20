import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

// Enum trạng thái xe
enum VehicleStatus { available, busy }

// Lớp Vehicle được cập nhật
class Vehicle {
  final String id;
  final String name;
  LatLng position;
  BitmapDescriptor? icon;
  DateTime lastUpdated;
  VehicleStatus status;

  LatLng? previousPosition;
  DateTime? previousLastUpdated;
  double? speedKmph;
  Duration? eta;
  String? address;
  int? batteryLevel;

  Vehicle({
    required this.id,
    required this.name,
    required this.position,
    this.icon,
    required this.lastUpdated,
    this.status = VehicleStatus.available,
    this.previousPosition,
    this.previousLastUpdated,
    this.speedKmph,
    this.eta,
    this.address,
    this.batteryLevel,
  });
}