// lib/view_models/map_view_model.dart
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../models/trip.dart';
import '../models/vehicle.dart';
import '../services/firebase_service.dart';
import '../services/google_maps_api_service.dart';
import '../services/location_service.dart';
import '../services/connect_mqtt.dart';

const String _publishTopic = 'Car/RX';
const String _subscribeTopic = 'Car/TX';

class MapViewModel extends ChangeNotifier {
  //--- SERVICES ---
  final GoogleMapsApiService _mapsApi = GoogleMapsApiService();
  final LocationService _locationService = LocationService();
  final FirebaseService _firebaseService = FirebaseService();
  late MQTTClientWrapper mqttWrapper;

  //--- STATE (Private) ---
  final Map<String, Vehicle> _vehicles = {};
  String? _focusedVehicleId;
  final Map<String, Trip> _activeTrips = {};
  final Map<MarkerId, Marker> _markers = {};
  Set<Polyline> _polylines = {};
  List<Map<String, dynamic>> _suggestedRoutes = [];
  int? _selectedRouteIndex;
  bool _isPlanningRoute = false;
  String _statusMessage = 'Sẵn sàng. Hãy chọn điểm đến.';
  double _statusOpacity = 1.0;
  Timer? _statusTimer;
  bool _showWaypoints = true;
  bool _isNavigationPanelExpanded = false;
  bool _isViewingHistory = false;
  Vehicle? _historyVehicleContext;
  DateTime? _historyDateContext;

  //--- STATE (Public Getters) ---
  Map<String, Vehicle> get vehicles => _vehicles;
  String? get focusedVehicleId => _focusedVehicleId;
  Map<String, Trip> get activeTrips => _activeTrips;
  Map<MarkerId, Marker> get markers => _markers;
  Set<Polyline> get polylines => _polylines;
  List<Map<String, dynamic>> get suggestedRoutes => _suggestedRoutes;
  int? get selectedRouteIndex => _selectedRouteIndex;
  bool get isPlanningRoute => _isPlanningRoute;
  String get statusMessage => _statusMessage;
  double get statusOpacity => _statusOpacity;
  bool get showWaypoints => _showWaypoints;
  bool get isNavigationPanelExpanded => _isNavigationPanelExpanded;
  bool get isViewingHistory => _isViewingHistory;
  Vehicle? get historyVehicleContext => _historyVehicleContext;
  DateTime? get historyDateContext => _historyDateContext;

  // --- CONTROLLERS ---
  final TextEditingController searchController = TextEditingController();
  final TextEditingController latCtrl = TextEditingController();
  final TextEditingController lngCtrl = TextEditingController();
  GoogleMapController? mapController;

  // --- Biến nội bộ ---
  BitmapDescriptor? _phoneIcon;
  BitmapDescriptor? _espVehicleIcon;
  StreamSubscription<Position>? _positionStreamSubscription;
  final Map<String, Timer> _vehicleSimulators = {};
  DateTime? _lastArrivalMessageTime;
  Timer? _addressDebounce;
  static const double arrivalRadiusMeters = 15.0;

  MapViewModel();

  Future<LatLng?> init() async {
    await _loadVehicleIcons();
    _simulateInitialVehicles();
    await _initMqtt();
    return await _initLocation();
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    _addressDebounce?.cancel();
    _positionStreamSubscription?.cancel();
    _vehicleSimulators.forEach((key, timer) => timer.cancel());
    mqttWrapper.disconnect();
    searchController.dispose();
    latCtrl.dispose();
    lngCtrl.dispose();
    super.dispose();
  }

  //--- PUBLIC METHODS ---
  void setMapController(GoogleMapController controller) {
    mapController = controller;
  }

  // --- LOGIC QUẢN LÝ LUỒNG LỊCH SỬ ---
  void startHistoryView(Vehicle vehicle) {
    _historyVehicleContext = vehicle;
  }

  void exitHistoryView() {
    _historyVehicleContext = null;
    _historyDateContext = null;
    clearHistoricalTripView();
  }

  Future<void> displayHistoricalTrip(List<LatLng> routePoints, DateTime date) async {
    cancelTripOrPlan();
    _activeTrips.clear();
    _isViewingHistory = true;
    _historyDateContext = date;
    _markers.removeWhere((key, value) => !key.value.startsWith('esp') && !key.value.startsWith('phone'));

    _polylines = {
      Polyline(
        polylineId: const PolylineId('historical_route'),
        points: routePoints,
        color: Colors.deepOrange,
        width: 6,
        zIndex: 5,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
      )
    };

    if (routePoints.isNotEmpty) {
      _updateWaypointOrDestMarker('history_start', routePoints.first, 'Bắt đầu', BitmapDescriptor.hueGreen);
      _updateWaypointOrDestMarker('history_end', routePoints.last, 'Kết thúc', BitmapDescriptor.hueRed);
    }

    if (mapController != null) {
      await _fitCameraToPolyline(routePoints, mapController!);
    }
    _updateAndShowStatusMessage("Đang xem lại lịch sử hành trình.");
    notifyListeners();
  }

  void clearHistoricalTripView() {
    _isViewingHistory = false;
    _polylines.removeWhere((p) => p.polylineId.value == 'historical_route');
    _markers.removeWhere((key, _) => key.value.startsWith('history_'));
    _updateAndShowStatusMessage("Sẵn sàng. Hãy chọn điểm đến.");
    _updateAllUIs();
    notifyListeners();
  }

  void setFocusedVehicle(String vehicleId) {
    if (_isViewingHistory) clearHistoricalTripView();
    final String? oldFocusedId = _focusedVehicleId;
    _focusedVehicleId = vehicleId;
    if (oldFocusedId != null) _updateVehicleMarker(oldFocusedId);
    _updateVehicleMarker(vehicleId);
    _updateAllWaypointMarkers();
    notifyListeners();
  }

  void setSelectedRoute(int index) {
    if (_isViewingHistory) clearHistoricalTripView();
    _selectedRouteIndex = index;
    _updateAllPolylines();
    notifyListeners();
  }

  void toggleNavigationPanel() {
    _isNavigationPanelExpanded = !_isNavigationPanelExpanded;
    notifyListeners();
  }

  void toggleWaypoints() {
    _showWaypoints = !_showWaypoints;
    if(!_isViewingHistory) {
      _updateAllWaypointMarkers();
    }
    notifyListeners();
  }

  void onMapTapped(LatLng tappedPoint) {
    if (_isViewingHistory) clearHistoricalTripView();
    if (_isPlanningRoute) return;
    final focusedVehicle = _vehicles[_focusedVehicleId];
    if (focusedVehicle != null && focusedVehicle.status == VehicleStatus.busy) return;

    searchController.clear();
    latCtrl.text = tappedPoint.latitude.toStringAsFixed(6);
    lngCtrl.text = tappedPoint.longitude.toStringAsFixed(6);
    _updateWaypointOrDestMarker('dest', tappedPoint, 'Điểm đến mới', BitmapDescriptor.hueGreen);
    notifyListeners();
  }

  Future<void> startNavigationProcess() async {
    if (_isViewingHistory) clearHistoricalTripView();
    final startVehicle = _vehicles[_focusedVehicleId];
    final lat = double.tryParse(latCtrl.text.trim());
    final lng = double.tryParse(lngCtrl.text.trim());

    if (startVehicle == null || lat == null || lng == null || startVehicle.status == VehicleStatus.busy) return;

    _clearPlanningState(keepDestinationMarker: true);

    _updateAndShowStatusMessage('Đang tìm tuyến đường...');

    final finalDestination = LatLng(lat, lng);
    List<Map<String, dynamic>> routes = await _mapsApi.getRoutes(startVehicle.position, finalDestination);

    if (routes.isEmpty) {
      _updateAndShowStatusMessage('Lỗi: Không tìm thấy đường đi.');
      _markers.removeWhere((key, _) => key.value == 'dest');
      notifyListeners();
      return;
    }

    _suggestedRoutes = routes;
    _selectedRouteIndex = 0;
    _isPlanningRoute = true;
    _updateAllUIs();
    _updateAndShowStatusMessage('Đã tìm thấy lộ trình. Hãy chọn và bắt đầu.');
  }

  void selectAndStartRoute({required bool isAutomatic}) async {
    if (_selectedRouteIndex == null || _focusedVehicleId == null) return;

    _isViewingHistory = false;

    final vehicleId = _focusedVehicleId!;
    final selectedRouteData = _suggestedRoutes[_selectedRouteIndex!];
    final vehicle = _vehicles[vehicleId]!;
    final originalRoute = selectedRouteData['points'] as List<LatLng>;
    final waypoints = _generateWaypoints(originalRoute, intervalMeters: 80.0);

    final String startAddress = await _mapsApi.getAddressFromLatLng(vehicle.position);
    final String endAddress = await _mapsApi.getAddressFromLatLng(originalRoute.last);

    final newTrip = Trip(
      vehicleId: vehicleId,
      startLocation: vehicle.position,
      startLocationAddress: startAddress,
      endLocation: originalRoute.last,
      endLocationAddress: endAddress,
      destinationName: searchController.text.isNotEmpty ? searchController.text : endAddress,
      routePoints: originalRoute,
      waypoints: waypoints,
      isAutomaticMode: isAutomatic,
      distanceText: selectedRouteData['distance'],
      durationText: selectedRouteData['duration'],
      distanceValue: selectedRouteData['distance_value'],
      durationValue: selectedRouteData['duration_value'],
      startTime: DateTime.now(),
    );

    _activeTrips[vehicleId] = newTrip;
    vehicle.status = VehicleStatus.busy;
    _isPlanningRoute = false;
    _suggestedRoutes.clear();
    _selectedRouteIndex = null;
    _isNavigationPanelExpanded = false;

    if (isAutomatic) {
      _sendAllWaypoints(vehicleId, waypoints);
    } else {
      _sendNextWaypoint(vehicleId);
    }

    if (vehicleId.startsWith('esp')) {
      _startVehicleSimulation(vehicleId, newTrip);
    }

    _updateAndShowStatusMessage('Đã bắt đầu hành trình tới $endAddress');
    _updateAllUIs();
  }

  void cancelTripOrPlan() {
    if (_isViewingHistory) {
      clearHistoricalTripView();
      return;
    }
    if (_isPlanningRoute) {
      _clearPlanningState(keepDestinationMarker: false);
      _updateAndShowStatusMessage('Đã hủy kế hoạch.');
      return;
    }
    if (_focusedVehicleId != null && _activeTrips.containsKey(_focusedVehicleId)) {
      _completeTrip(_focusedVehicleId!);
    }
  }

  String translateDuration(String duration) {
    if (duration.isEmpty) return '';
    return duration.replaceAll('hours', 'giờ').replaceAll('hour', 'giờ').replaceAll('mins', 'phút').replaceAll('min', 'phút');
  }

  String formatDuration(Duration duration) {
    String twoDigits(int n) => n.toString().padLeft(2, "0");
    int minutes = duration.inMinutes.remainder(60);
    int seconds = duration.inSeconds.remainder(60);
    if (duration.inHours > 0) return "${duration.inHours} giờ $minutes phút";
    if (minutes > 0) return "$minutes phút ${twoDigits(seconds)} giây";
    return "$seconds giây";
  }

  Future<void> _initMqtt() async {
    final clientId = 'flutter_client_${DateTime.now().millisecondsSinceEpoch}';
    mqttWrapper = MQTTClientWrapper();
    try {
      await mqttWrapper.prepareMqttClient(
        broker: 'b2113cd731dd42d48ff0f5a193054a6a.s1.eu.hivemq.cloud',
        port: 8883,
        username: 'okai_tank',
        password: 'Okai12345',
        clientId: clientId,
        topics: [_subscribeTopic],
        onMessage: _handleMqttMessage,
      );
      _updateAndShowStatusMessage("Đã kết nối tới máy chủ.");
    } catch (e) {
      _updateAndShowStatusMessage("Lỗi kết nối MQTT: $e");
    }
  }

  void _handleMqttMessage(String topic, String payload) {
    try {
      final data = jsonDecode(payload) as Map<String, dynamic>;
      final vehicleId = data['id'] as String? ?? 'unknown';
      _updateVehicleLocationFromMqtt(data);
      final trip = _activeTrips[vehicleId];
      if (trip != null) {
        if (data['type'] == 'live_location') {
          _handleProgressTracking(trip, data);
        } else if (data['type'] == 'arrival' && !trip.isAutomaticMode) {
          _handleArrivalMessageLogic(trip);
        }
      }
    } catch (e) {
      print("Lỗi phân tích JSON từ MQTT: $e");
    }
  }

  void _handleProgressTracking(Trip trip, Map<String, dynamic> data) {
    if (trip.currentWaypointIndex >= trip.waypoints.length) return;
    final vehiclePosition = LatLng(data['lat'] as double, data['lng'] as double);
    final nextWaypoint = trip.waypoints[trip.currentWaypointIndex];
    final distanceToNextWaypoint = Geolocator.distanceBetween(vehiclePosition.latitude, vehiclePosition.longitude, nextWaypoint.latitude, nextWaypoint.longitude);
    if (distanceToNextWaypoint < arrivalRadiusMeters) {
      final now = DateTime.now();
      if (_lastArrivalMessageTime != null && now.difference(_lastArrivalMessageTime!).inSeconds < 3) return;
      _lastArrivalMessageTime = now;
      trip.currentWaypointIndex++;
      _updateAllWaypointMarkers();
      if (trip.currentWaypointIndex >= trip.waypoints.length) {
        _handleEndOfLeg(trip);
      } else if (!trip.isAutomaticMode) {
        _sendNextWaypoint(trip.vehicleId);
      }
      notifyListeners();
    }
  }

  void _handleArrivalMessageLogic(Trip trip) {
    final now = DateTime.now();
    if (_lastArrivalMessageTime != null && now.difference(_lastArrivalMessageTime!).inSeconds < 2) return;
    _lastArrivalMessageTime = now;
    trip.currentWaypointIndex++;
    _updateAllWaypointMarkers();
    if (trip.currentWaypointIndex >= trip.waypoints.length) {
      _handleEndOfLeg(trip);
    } else {
      _sendNextWaypoint(trip.vehicleId);
    }
    notifyListeners();
  }

  void _handleEndOfLeg(Trip trip) async {
    if (!trip.isOnReturnJourney) {
      _updateAndShowStatusMessage('Xe ${trip.vehicleId} đã đến đích!');
      await _saveTripToFirebase(trip, isReturnJourney: false);
      final returnStartPoint = trip.endLocation;
      final returnEndPoint = trip.startLocation;
      List<Map<String, dynamic>> returnRoutes = await _mapsApi.getRoutes(returnStartPoint, returnEndPoint);
      if (returnRoutes.isEmpty) {
        _completeTrip(trip.vehicleId);
        return;
      }
      final returnRouteData = returnRoutes.first;
      final originalReturnRoute = returnRouteData['points'] as List<LatLng>;
      final processedReturnWaypoints = _generateWaypoints(originalReturnRoute, intervalMeters: 70.0);
      final returnTrip = Trip(
        vehicleId: trip.vehicleId,
        startLocation: trip.endLocation, startLocationAddress: trip.endLocationAddress,
        endLocation: trip.startLocation, endLocationAddress: trip.startLocationAddress,
        destinationName: "Về: ${trip.startLocationAddress}",
        routePoints: originalReturnRoute, waypoints: processedReturnWaypoints,
        isAutomaticMode: trip.isAutomaticMode,
        distanceText: returnRouteData['distance'], durationText: returnRouteData['duration'],
        distanceValue: returnRouteData['distance_value'], durationValue: returnRouteData['duration_value'],
        startTime: DateTime.now(),
        isOnReturnJourney: true, currentWaypointIndex: 1,
      );
      _activeTrips[trip.vehicleId] = returnTrip;
      if (trip.vehicleId.startsWith('esp')) {
        _startVehicleSimulation(trip.vehicleId, returnTrip);
      }
      if (returnTrip.isAutomaticMode) {
        _sendAllWaypoints(returnTrip.vehicleId, returnTrip.waypoints);
      } else {
        _sendNextWaypoint(returnTrip.vehicleId);
      }
    } else {
      _updateAndShowStatusMessage('Hành trình của ${trip.vehicleId} đã hoàn tất.');
      await _saveTripToFirebase(trip, isReturnJourney: true);
      _completeTrip(trip.vehicleId);
    }
    _updateAllUIs();
  }

  void _completeTrip(String vehicleId) {
    _vehicleSimulators[vehicleId]?.cancel();
    _vehicleSimulators.remove(vehicleId);
    final vehicle = _vehicles[vehicleId];
    if (vehicle != null) {
      vehicle.status = VehicleStatus.available;
    }
    _activeTrips.remove(vehicleId);
    _updateAndShowStatusMessage("${vehicles[vehicleId]?.name} đã sẵn sàng.");
    _updateAllUIs();
  }

  void _sendAllWaypoints(String vehicleId, List<LatLng> waypoints) {
    if (waypoints.isEmpty) return;
    List<Map<String, double>> pointsList = waypoints.map((p) => {'lat': p.latitude, 'lng': p.longitude}).toList();
    Map<String, dynamic> payloadMap = {'id': vehicleId, 'command': 'navigate_route', 'route': pointsList};
    final payload = jsonEncode(payloadMap);
    mqttWrapper.publishMessage(_publishTopic, payload);
  }

  void _sendNextWaypoint(String vehicleId) {
    final trip = _activeTrips[vehicleId];
    if (trip == null || trip.currentWaypointIndex >= trip.waypoints.length) return;
    final nextWaypoint = trip.waypoints[trip.currentWaypointIndex];
    final Map<String, dynamic> payloadMap = {'id': vehicleId, 'lat': nextWaypoint.latitude, 'lng': nextWaypoint.longitude, 'status': false};
    final payload = jsonEncode(payloadMap);
    mqttWrapper.publishMessage(_publishTopic, payload);
  }

  void _startVehicleSimulation(String vehicleId, Trip trip) {
    _vehicleSimulators[vehicleId]?.cancel();
    int currentPointIndex = 0;
    final routePoints = trip.routePoints;
    int currentBattery = (_vehicles[vehicleId]?.batteryLevel ?? 100);

    if (routePoints.length < 2) {
      _handleEndOfLeg(trip);
      return;
    }
    _vehicleSimulators[vehicleId] = Timer.periodic(const Duration(milliseconds: 200), (timer) {
      if (currentPointIndex >= routePoints.length) {
        timer.cancel();
        _vehicleSimulators.remove(vehicleId);
        final finalTripState = _activeTrips[vehicleId];
        if (finalTripState != null) {
          _handleEndOfLeg(finalTripState);
        }
        return;
      }

      if (currentPointIndex % 100 == 0 && currentBattery > 0) {
        currentBattery--;
      }

      final newPosition = routePoints[currentPointIndex];
      final fakeMqttPayload = {
        'id': vehicleId,
        'lat': newPosition.latitude,
        'lng': newPosition.longitude,
        'type': 'live_location',
        'battery': currentBattery,
      };

      mqttWrapper.publishMessage(_subscribeTopic, jsonEncode(fakeMqttPayload));
      _handleMqttMessage(_subscribeTopic, jsonEncode(fakeMqttPayload));
      currentPointIndex++;
    });
  }

  Future<void> _saveTripToFirebase(Trip trip, {required bool isReturnJourney}) async {
    try {
      await _firebaseService.saveTrip(trip, isReturnJourney: isReturnJourney);
    } catch (e) {
      _updateAndShowStatusMessage('Lỗi lưu lịch sử: $e');
    }
  }

  Future<void> _fitCameraToPolyline(List<LatLng> pts, GoogleMapController mapCtrl) async {
    if (pts.isEmpty) return;
    double minLat = pts.first.latitude, maxLat = pts.first.latitude;
    double minLng = pts.first.longitude, maxLng = pts.first.longitude;
    for (final p in pts) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }
    final bounds = LatLngBounds(
      southwest: LatLng(minLat, minLng),
      northeast: LatLng(maxLat, maxLng),
    );
    await mapCtrl.animateCamera(CameraUpdate.newLatLngBounds(bounds, 60.0));
  }

  Future<void> _loadVehicleIcons() async {
    _phoneIcon = await BitmapDescriptor.asset(const ImageConfiguration(size: Size(70, 70)), 'assets/images/vitrixe.png');
    _espVehicleIcon = await BitmapDescriptor.asset(const ImageConfiguration(size: Size(70, 70)), 'assets/images/xeesp01.png');
  }

  void _simulateInitialVehicles() {
    final initialPosition = const LatLng(21.028511, 105.804817);
    _vehicles['phone'] = Vehicle(id: 'phone', name: 'Điện thoại của tôi', position: initialPosition, icon: _phoneIcon, lastUpdated: DateTime.now());
    _focusedVehicleId = 'phone';
    _updateVehicleMarker('phone');
    final vehiclePositions = [const LatLng(21.03, 105.80), const LatLng(21.016378, 105.912265)];
    for (int i = 0; i < vehiclePositions.length; i++) {
      final vehicleId = 'esp${i + 1}';
      if (!_vehicles.containsKey(vehicleId)) {
        _vehicles[vehicleId] = Vehicle(id: vehicleId, name: 'Xe ESP ${i + 1}', position: vehiclePositions[i], icon: _espVehicleIcon, lastUpdated: DateTime.now());
        _updateVehicleMarker(vehicleId);
      }
    }
    notifyListeners();
  }

  Future<LatLng?> _initLocation() async {
    try {
      final pos = await _locationService.grantPermissionAndGetPosition();
      final currentPos = LatLng(pos.latitude, pos.longitude);
      if (_vehicles.containsKey('phone')) {
        _vehicles['phone']!.position = currentPos;
        _updateVehicleMarker('phone');
      }
      _positionStreamSubscription = _locationService.getPositionStream().listen((Position position) {
        final newPosition = LatLng(position.latitude, position.longitude);
        if (_vehicles.containsKey('phone')) {
          _vehicles['phone']!.position = newPosition;
          _vehicles['phone']!.lastUpdated = DateTime.now();
          _updateVehicleMarker('phone');
        }
      });
      notifyListeners();
      return currentPos;
    } catch (e) {
      _updateAndShowStatusMessage("Lỗi vị trí: $e");
      return null;
    }
  }

  void _clearPlanningState({bool keepDestinationMarker = false}) {
    _isPlanningRoute = false;
    _suggestedRoutes.clear();
    _selectedRouteIndex = null;
    if (!keepDestinationMarker) {
      _markers.removeWhere((key, _) => key.value == 'dest');
    }
    _updateAllUIs();
  }

  List<LatLng> _generateWaypoints(List<LatLng> originalRoutePoints, {double intervalMeters = 70.0}) {
    if (originalRoutePoints.length < 2) return originalRoutePoints;
    List<LatLng> waypoints = [originalRoutePoints.first];
    double distanceAccumulated = 0.0;
    for (int i = 0; i < originalRoutePoints.length - 1; i++) {
      LatLng p1 = originalRoutePoints[i];
      LatLng p2 = originalRoutePoints[i + 1];
      double segmentDistance = Geolocator.distanceBetween(p1.latitude, p1.longitude, p2.latitude, p2.longitude);
      if (distanceAccumulated + segmentDistance < intervalMeters) {
        distanceAccumulated += segmentDistance;
      } else {
        double distanceCoveredInSegment = 0.0;
        LatLng currentPointInSegment = p1;
        while (distanceAccumulated + (segmentDistance - distanceCoveredInSegment) >= intervalMeters) {
          double remainingDistanceToWaypoint = intervalMeters - distanceAccumulated;
          double ratio = remainingDistanceToWaypoint / (segmentDistance - distanceCoveredInSegment);
          LatLng newWaypoint = LatLng(currentPointInSegment.latitude + ratio * (p2.latitude - currentPointInSegment.latitude), currentPointInSegment.longitude + ratio * (p2.longitude - currentPointInSegment.longitude));
          waypoints.add(newWaypoint);
          distanceCoveredInSegment += remainingDistanceToWaypoint;
          currentPointInSegment = newWaypoint;
          distanceAccumulated = 0.0;
        }
        distanceAccumulated += (segmentDistance - distanceCoveredInSegment);
      }
    }
    waypoints.add(originalRoutePoints.last);
    return waypoints;
  }

  void _updateTraveledPath(Trip trip, LatLng currentVehiclePosition) {
    double minDistance = double.infinity;
    int closestPointIndex = -1;
    for (int i = 0; i < trip.routePoints.length; i++) {
      final distance = Geolocator.distanceBetween(
        currentVehiclePosition.latitude, currentVehiclePosition.longitude,
        trip.routePoints[i].latitude, trip.routePoints[i].longitude,
      );
      if (distance < minDistance) {
        minDistance = distance;
        closestPointIndex = i;
      }
    }
    if (closestPointIndex != -1) {
      trip.traveledRoutePoints = trip.routePoints.sublist(0, closestPointIndex + 1);
      trip.traveledRoutePoints.add(currentVehiclePosition);
    }
  }

  Set<Polyline> _createPolylineSet({ required String routeId, required List<LatLng> points, required bool isSelected, VoidCallback? onTap,}) {
    final trip = _activeTrips[routeId];
    Color borderColor, fillColor;
    int outerWidth = 10, innerWidth = 6;
    int zIndexBase = isSelected ? 2 : 0;
    if (isSelected) {
      if (trip != null) {
        borderColor = trip.isOnReturnJourney ? const Color(0xFF6a1b9a) : const Color(0xFF2e7d32);
        fillColor = trip.isOnReturnJourney ? const Color(0xFFab47bc) : const Color(0xFF66bb6a);
      } else {
        borderColor = const Color(0xFF0b51a8);
        fillColor = const Color(0xFF4285F4);
      }
    } else {
      borderColor = const Color(0xFF8ab4f8);
      fillColor = const Color(0xFFc4d8f9);
      outerWidth = 9;
      innerWidth = 5;
    }

    return {
      Polyline(polylineId: PolylineId('${routeId}_border'), points: points, color: borderColor, width: outerWidth, zIndex: zIndexBase, startCap: Cap.roundCap, endCap: Cap.roundCap, jointType: JointType.round, consumeTapEvents: true, onTap: onTap),
      Polyline(polylineId: PolylineId('${routeId}_fill'), points: points, color: fillColor, width: innerWidth, zIndex: zIndexBase + 1, startCap: Cap.roundCap, endCap: Cap.roundCap, jointType: JointType.round, consumeTapEvents: true, onTap: onTap),
    };
  }

  //--- PRIVATE METHODS (UI UPDATERS) ---
  void _updateAllUIs() {
    if (_isViewingHistory) return;
    _updateAllVehicleMarkers();
    _updateAllPolylines();
    _updateAllWaypointMarkers();
  }

  void _updateAllVehicleMarkers() {
    _vehicles.keys.forEach(_updateVehicleMarker);
  }

  void _updateAllPolylines() {
    if (_isViewingHistory) return;
    final updatedPolylines = <Polyline>{};
    if (_isPlanningRoute) {
      for (int i = 0; i < _suggestedRoutes.length; i++) {
        updatedPolylines.addAll(_createPolylineSet(
            routeId: 'plan_$i',
            points: _suggestedRoutes[i]['points'],
            isSelected: i == _selectedRouteIndex,
            onTap: () {
              if (_isPlanningRoute) setSelectedRoute(i);
            }
        ));
      }
    }
    _activeTrips.forEach((vehicleId, trip) {
      final tripColor = trip.isOnReturnJourney ? const Color(0xFFab47bc) : const Color(0xFF66bb6a);
      updatedPolylines.add(Polyline(
        polylineId: PolylineId('${vehicleId}_full_route_colored'),
        points: trip.routePoints,
        color: tripColor,
        width: 8,
        zIndex: 1,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
      ));
      if (trip.traveledRoutePoints.isNotEmpty) {
        updatedPolylines.add(Polyline(
          polylineId: PolylineId('${vehicleId}_traveled_route_gray'),
          points: trip.traveledRoutePoints,
          color: const Color(0xFF9E9E9E),
          width: 8,
          zIndex: 2,
          startCap: Cap.roundCap,
          endCap: Cap.roundCap,
        ));
      }
    });
    _polylines = updatedPolylines;
  }

  void _updateAllWaypointMarkers() {
    if (_isViewingHistory) return;
    _markers.removeWhere((key, value) => key.value.startsWith('waypoint_') || key.value == 'dest');
    if (!_showWaypoints) return;
    final focusedTrip = _activeTrips[_focusedVehicleId];
    if (focusedTrip != null) {
      for (int i = 0; i < focusedTrip.waypoints.length; i++) {
        final point = focusedTrip.waypoints[i];
        String title = 'Chặng $i';
        double hue = BitmapDescriptor.hueViolet;
        if (i < focusedTrip.currentWaypointIndex) {
          title += ' (Đã qua)';
          hue = BitmapDescriptor.hueAzure;
        } else if (i == focusedTrip.currentWaypointIndex) {
          title += ' (Hiện tại)';
          hue = BitmapDescriptor.hueRed;
        }
        _updateWaypointOrDestMarker('waypoint_${focusedTrip.vehicleId}_$i', point, title, hue);
      }
    }
  }

  void _updateVehicleMarker(String vehicleId) {
    final vehicle = _vehicles[vehicleId];
    if (vehicle == null) return;
    final isSelected = vehicleId == _focusedVehicleId;
    double alpha = isSelected ? 1.0 : 0.7;
    if (vehicle.status == VehicleStatus.busy) alpha = isSelected ? 0.8 : 0.5;

    String snippet = vehicle.status == VehicleStatus.busy ? 'Đang bận' : 'Sẵn sàng';
    if(vehicle.batteryLevel != null) {
      snippet += ' - Pin: ${vehicle.batteryLevel}%';
    }

    _markers[MarkerId(vehicle.id)] = Marker(
      markerId: MarkerId(vehicle.id),
      position: vehicle.position,
      infoWindow: InfoWindow(title: vehicle.name, snippet: snippet),
      icon: vehicle.icon ?? BitmapDescriptor.defaultMarker,
      alpha: alpha,
      zIndex: isSelected ? 5.0 : 1.0,
      onTap: () => setFocusedVehicle(vehicleId),
    );
  }

  void _updateWaypointOrDestMarker(String id, LatLng pos, String title, double hue) {
    _markers[MarkerId(id)] = Marker(markerId: MarkerId(id),
        position: pos,
        infoWindow: InfoWindow(title: title),
        icon: BitmapDescriptor.defaultMarkerWithHue(hue));
  }

  void _updateAndShowStatusMessage(String message) {
    _statusTimer?.cancel();
    _statusMessage = message;
    _statusOpacity = 1.0;
    notifyListeners();
    _statusTimer = Timer(const Duration(seconds: 4), () {
      _statusOpacity = 0.0;
      notifyListeners();
    });
  }

  void _updateVehicleLocationFromMqtt(Map<String, dynamic> data) {
    final vehicleId = data['id'] as String? ?? 'unknown_vehicle';
    final vehiclePosition = LatLng(data['lat'] as double, data['lng'] as double);
    final battery = data['battery'] as int?;
    Vehicle? vehicle = _vehicles[vehicleId];

    if (vehicle == null) {
      _vehicles[vehicleId] = Vehicle(
        id: vehicleId,
        name: 'Xe ESP - ${vehicleId.toUpperCase()}',
        position: vehiclePosition,
        icon: _espVehicleIcon,
        lastUpdated: DateTime.now(),
        batteryLevel: battery,
      );
      _fetchAddressForVehicle(vehicleId, vehiclePosition);
    } else {
      vehicle.previousPosition = vehicle.position;
      vehicle.previousLastUpdated = vehicle.lastUpdated;
      vehicle.position = vehiclePosition;
      vehicle.lastUpdated = DateTime.now();
      if (battery != null) {
        vehicle.batteryLevel = battery;
      }

      if (vehicle.previousPosition != null && vehicle.previousLastUpdated != null) {
        double distanceDelta = Geolocator.distanceBetween(vehicle.previousPosition!.latitude, vehicle.previousPosition!.longitude, vehicle.position.latitude, vehicle.position.longitude);
        int timeDeltaSeconds = vehicle.lastUpdated.difference(vehicle.previousLastUpdated!).inSeconds;
        vehicle.speedKmph = (timeDeltaSeconds > 0) ? (distanceDelta / timeDeltaSeconds) * 3.6 : 0;
      }

      final trip = _activeTrips[vehicleId];
      if (trip != null) {
        _updateTraveledPath(trip, vehiclePosition);
        double distanceTraveled = 0;
        if (trip.currentWaypointIndex > 0) {
          for (int i = 0; i < trip.currentWaypointIndex - 1; i++) {
            distanceTraveled += Geolocator.distanceBetween(trip.waypoints[i].latitude, trip.waypoints[i].longitude, trip.waypoints[i + 1].latitude, trip.waypoints[i + 1].longitude);
          }
          distanceTraveled += Geolocator.distanceBetween(trip.waypoints[trip.currentWaypointIndex - 1].latitude, trip.waypoints[trip.currentWaypointIndex - 1].longitude, vehicle.position.latitude, vehicle.position.longitude);
        }
        if (trip.distanceValue > 0) {
          double progressRatio = (distanceTraveled / trip.distanceValue).clamp(0.0, 1.0);
          int remainingSeconds = (trip.durationValue * (1 - progressRatio)).round();
          vehicle.eta = Duration(seconds: remainingSeconds);
        } else {
          vehicle.eta = Duration.zero;
        }
      } else {
        vehicle.eta = null;
      }

      if (_addressDebounce?.isActive ?? false) _addressDebounce?.cancel();
      _addressDebounce = Timer(const Duration(seconds: 15), () {
        _fetchAddressForVehicle(vehicleId, vehiclePosition);
      });
    }

    if (!_isViewingHistory) {
      _updateAllUIs();
    } else {
      _updateVehicleMarker(vehicleId);
    }
    notifyListeners();
  }

  Future<void> _fetchAddressForVehicle(String vehicleId, LatLng position) async {
    final vehicle = _vehicles[vehicleId];
    if (vehicle == null) return;
    try {
      final newAddress = await _mapsApi.getAddressFromLatLng(position);
      if (newAddress.isNotEmpty) {
        vehicle.address = newAddress;
        notifyListeners();
      }
    } catch (e) {
      print("Lỗi lấy địa chỉ: $e");
    }
  }
}