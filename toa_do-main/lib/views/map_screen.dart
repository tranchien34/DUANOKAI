// lib/views/map_screen.dart

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';

import '../models/trip.dart';
import '../models/vehicle.dart';
import '../view_models/map_view_model.dart';
import '../search_screen.dart';
import '../trip_history_screen.dart';
import '../services/google_maps_api_service.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  GoogleMapController? _mapCtrl;
  MapType _currentMapType = MapType.normal;

  @override
  void initState() {
    super.initState();
    _initializeMapAndMoveCamera();
  }

  /// Hàm async để đợi lấy vị trí ban đầu và di chuyển camera đến đó.
  void _initializeMapAndMoveCamera() async {
    // Đợi frame đầu tiên được render để tránh lỗi context
    await WidgetsBinding.instance.endOfFrame;

    final viewModel = Provider.of<MapViewModel>(context, listen: false);
    final LatLng? initialPosition = await viewModel.init();

    if (initialPosition != null && _mapCtrl != null && mounted) {
      _mapCtrl!.animateCamera(
        CameraUpdate.newLatLngZoom(initialPosition, 16.0),
      );
    }
  }

  /// Hàm hiển thị dialog chọn xe
  void _showVehicleSelector(BuildContext context, MapViewModel viewModel) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Chọn phương tiện'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: viewModel.vehicles.length,
              itemBuilder: (BuildContext context, int index) {
                final vehicle = viewModel.vehicles.values.elementAt(index);
                final isFocused = vehicle.id == viewModel.focusedVehicleId;
                final isBusy = vehicle.status == VehicleStatus.busy;
                return ListTile(
                  leading: Icon(
                      vehicle.id == 'phone' ? Icons.phone_android : Icons.directions_car,
                      color: isBusy ? Colors.grey : (isFocused ? Theme.of(context).primaryColor : Colors.black54)),
                  title: Text(vehicle.name, style: TextStyle(
                      fontWeight: isFocused ? FontWeight.bold : FontWeight.normal, color: isBusy ? Colors.grey : Colors.black)),
                  trailing: isBusy
                      ? Chip(label: const Text('Bận', style: TextStyle(color: Colors.white, fontSize: 10)), backgroundColor: Colors.orange, padding: const EdgeInsets.symmetric(horizontal: 4), materialTapTargetSize: MaterialTapTargetSize.shrinkWrap)
                      : null,
                  onTap: () {
                    if (isBusy) return;
                    viewModel.setFocusedVehicle(vehicle.id);
                    _mapCtrl?.animateCamera(CameraUpdate.newLatLngZoom(vehicle.position, 16));
                    Navigator.of(context).pop();
                  },
                );
              },
            ),
          ),
        );
      },
    );
  }

  /// Widget tùy chỉnh cho mỗi lựa chọn loại bản đồ, dùng Icon
  Widget _buildMapTypeChoice({
    required IconData icon,
    required String label,
    required MapType type,
  }) {
    final bool isSelected = _currentMapType == type;
    final Color color = isSelected ? Theme.of(context).primaryColor : Colors.grey.shade600;

    return GestureDetector(
      onTap: () {
        setState(() {
          _currentMapType = type;
        });
        Navigator.of(context).pop();
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 68,
            height: 68,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isSelected ? color : Colors.grey.shade300,
                width: 2.0,
              ),
            ),
            child: Icon(
              icon,
              size: 40,
              color: color,
            ),
          ),
          const SizedBox(height: 8),
          Text(label, style: TextStyle(
            color: color,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          )),
        ],
      ),
    );
  }

  /// Hàm hiển thị dialog chọn loại bản đồ với giao diện dùng Icon
  void _showMapTypeDialog() {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Chọn loại bản đồ', textAlign: TextAlign.center),
          content: Wrap(
            alignment: WrapAlignment.spaceAround,
            spacing: 12.0,
            runSpacing: 12.0,
            children: [
              _buildMapTypeChoice(
                icon: Icons.map_outlined,
                label: 'Mặc định',
                type: MapType.normal,
              ),
              _buildMapTypeChoice(
                icon: Icons.satellite_alt_outlined,
                label: 'Vệ tinh',
                type:  MapType.hybrid,
              ),
              _buildMapTypeChoice(
                icon: Icons.terrain_outlined,
                label: 'Địa hình',
                type: MapType.terrain,
              ),
            ],
          ),
          actions: [
            Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Đóng'),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = Provider.of<MapViewModel>(context);

    return PopScope(
      canPop: !viewModel.isViewingHistory,
      onPopInvoked: (didPop) {
        if (didPop) return;

        if (viewModel.isViewingHistory && viewModel.historyVehicleContext != null) {
          // THAY ĐỔI 3: Dùng push và truyền initialDate
          Navigator.push<Map<String, dynamic>>(
            context,
            MaterialPageRoute(
              builder: (context) => TripHistoryScreen(
                vehicleId: viewModel.historyVehicleContext!.id,
                vehicleName: viewModel.historyVehicleContext!.name,
                initialDate: viewModel.historyDateContext, // Truyền ngày đã lưu
              ),
            ),
          ).then((newResult) {
            if (newResult != null && mounted) {
              final route = newResult['route'] as List<LatLng>;
              final date = newResult['date'] as DateTime;
              viewModel.displayHistoricalTrip(route, date);
            } else {
              viewModel.exitHistoryView();
            }
          });
        }
      },
      child: Scaffold(
        body: Stack(
          children: [
            GoogleMap(
              initialCameraPosition: const CameraPosition(
                target: LatLng(21.028511, 105.804817),
                zoom: 14,
              ),
              onMapCreated: (c) {
                _mapCtrl = c;
                viewModel.setMapController(c);
              },
              myLocationEnabled: true,
              myLocationButtonEnabled: false,
              markers: Set<Marker>.of(viewModel.markers.values),
              polylines: viewModel.polylines,
              mapType: _currentMapType,
              onTap: viewModel.onMapTapped,
            ),
            _buildTopControls(context, viewModel),
            _buildBottomPanels(context, viewModel),
            _buildMapActionButtons(context, viewModel),
          ],
        ),
      ),
    );
  }

  // --- WIDGETS ---

  Widget _buildTopControls(BuildContext context, MapViewModel viewModel) {
    return Positioned(
      top: 10, left: 10, right: 10,
      child: Column(
        children: [
          Card(
            elevation: 6,
            child: Padding(
              padding: const EdgeInsets.all(8.0),
              child: Row(children: [
                Expanded(child: TextField(controller: viewModel.latCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(hintText: 'Lat Đích', border: InputBorder.none))),
                const SizedBox(width: 6),
                Expanded(child: TextField(controller: viewModel.lngCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(hintText: 'Lng Đích', border: InputBorder.none))),
                IconButton(
                    icon: Icon(Icons.route, color: Theme.of(context).primaryColor, size: 30),
                    onPressed: viewModel.startNavigationProcess,
                    tooltip: 'Tìm đường'),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          Card(
            elevation: 6,
            child: TextField(
              controller: viewModel.searchController,
              readOnly: true,
              onTap: () async {
                final result = await Navigator.of(context).push(
                    MaterialPageRoute(builder: (context) => const SearchScreen(googleApiKey: googleApiKey)));
                if (result != null && result is Map && mounted) {
                  final location = result['location'] as LatLng;
                  viewModel.searchController.text = result['description'];
                  viewModel.latCtrl.text = location.latitude.toStringAsFixed(6);
                  viewModel.lngCtrl.text = location.longitude.toStringAsFixed(6);
                  viewModel.onMapTapped(location);
                  _mapCtrl?.animateCamera(CameraUpdate.newLatLngZoom(location, 16));
                }
              },
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search, color: Colors.grey),
                hintText: 'Tìm kiếm địa điểm...',
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 15.0, horizontal: 10.0),
                suffixIcon: viewModel.searchController.text.isNotEmpty
                    ? IconButton(
                  icon: const Icon(Icons.clear, color: Colors.grey),
                  onPressed: () {
                    viewModel.searchController.clear();
                    viewModel.latCtrl.clear();
                    viewModel.lngCtrl.clear();
                    viewModel.cancelTripOrPlan();
                  },
                ) : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomPanels(BuildContext context, MapViewModel viewModel) {
    if (viewModel.isViewingHistory) {
      return const SizedBox.shrink();
    }
    if (viewModel.isPlanningRoute) {
      return Positioned(bottom: 0, left: 0, right: 0, child: _buildRouteSelectionPanel(context, viewModel));
    }
    if (viewModel.focusedVehicleId != null) {
      final vehicle = viewModel.vehicles[viewModel.focusedVehicleId];
      if (vehicle != null) {
        final trip = viewModel.activeTrips[viewModel.focusedVehicleId];
        if (trip != null) {
          return Positioned(bottom: 0, left: 0, right: 0, child: _buildNavigationSummaryPanel(context, viewModel, trip, vehicle));
        }
        return Positioned(bottom: 0, left: 0, right: 0, child: _buildVehicleInfoPanel(context, vehicle));
      }
    }
    return Positioned(bottom: 10, left: 0, right: 0, child: _buildStatusAndInfoContent(context, viewModel));
  }

  Widget _buildRouteSelectionPanel(BuildContext context, MapViewModel viewModel) {
    final focusedVehicleName = viewModel.vehicles[viewModel.focusedVehicleId]?.name ?? 'xe được chọn';
    return Card(
      margin: EdgeInsets.zero,
      elevation: 10,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.only(topLeft: Radius.circular(20), topRight: Radius.circular(20))),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(child: Text('Chọn lộ trình cho $focusedVehicleName', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
            const SizedBox(height: 16),
            _buildRouteTabs(context, viewModel),
            const Divider(height: 24),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (viewModel.selectedRouteIndex != null && viewModel.suggestedRoutes.isNotEmpty) ...[
                    RichText(
                      text: TextSpan(
                        style: const TextStyle(color: Colors.black87, fontSize: 22, height: 1.4),
                        children: [
                          TextSpan(text: '${viewModel.translateDuration(viewModel.suggestedRoutes[viewModel.selectedRouteIndex!]['duration'])} ',
                              style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green)),
                          TextSpan(
                              text: '(${viewModel.suggestedRoutes[viewModel.selectedRouteIndex!]['distance']})',
                              style: const TextStyle(color: Colors.grey, fontSize: 18)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.navigation, color: Colors.white),
                      label: const Text('Bắt đầu', style: TextStyle(color: Colors.white, fontSize: 18)),
                      onPressed: viewModel.selectedRouteIndex == null ? null : () async {
                        final bool? selectedModeIsAuto = await showDialog<bool>(
                          context: context,
                          builder: (BuildContext context) => AlertDialog(
                            title: const Text('Chọn chế độ điều hướng'),
                            content: const Text('Bạn muốn xe chạy tự động toàn bộ tuyến đường hay điều khiển từng chặng?'),
                            actions: <Widget>[
                              TextButton(child: const Text('Thủ công'), onPressed: () => Navigator.of(context).pop(false)),
                              TextButton(child: const Text('Tự động'), onPressed: () => Navigator.of(context).pop(true)),
                            ],
                          ),
                        );
                        if (selectedModeIsAuto != null) {
                          viewModel.selectAndStartRoute(isAutomatic: selectedModeIsAuto);
                        }
                      },
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Theme.of(context).primaryColor,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: viewModel.cancelTripOrPlan,
                      child: const Text('HỦY BỎ', style: TextStyle(color: Colors.red)),
                      style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.red), padding: const EdgeInsets.symmetric(vertical: 14)),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusAndInfoContent(BuildContext context, MapViewModel viewModel) {
    return Padding(
      padding: const EdgeInsets.only(left: 10, right: 50, bottom: 8),
      child: AnimatedOpacity(
        opacity: viewModel.statusOpacity,
        duration: const Duration(milliseconds: 700),
        child: Card(
          elevation: 4,
          color: Colors.black.withOpacity(0.7),
          child: Padding(
            padding: const EdgeInsets.all(10.0),
            child: Text('Trạng thái: ${viewModel.statusMessage}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
          ),
        ),
      ),
    );
  }

  Widget _buildRouteTabs(BuildContext context, MapViewModel viewModel) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: List.generate(viewModel.suggestedRoutes.length, (index) {
          final route = viewModel.suggestedRoutes[index];
          final isSelected = index == viewModel.selectedRouteIndex;
          final color = Theme.of(context).primaryColor;
          return GestureDetector(
            onTap: () => viewModel.setSelectedRoute(index),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
              margin: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: isSelected ? color.withOpacity(0.1) : Colors.transparent,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: isSelected ? color : Colors.grey.shade300, width: 1.5),
              ),
              child: Row(
                children: [
                  Icon(Icons.drive_eta, color: isSelected ? color : Colors.grey, size: 20),
                  const SizedBox(width: 8),
                  Text(viewModel.translateDuration(route['duration']), style: TextStyle(fontSize: 16, color: isSelected ? color : Colors.black87, fontWeight: isSelected ? FontWeight.bold : FontWeight.normal)),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildVehicleInfoPanel(BuildContext context, Vehicle vehicle) {
    final viewModel = Provider.of<MapViewModel>(context, listen: false);
    final statusText = vehicle.status == VehicleStatus.available ? "Sẵn sàng" : "Đang bận";
    final statusColor = vehicle.status == VehicleStatus.available ? Colors.green.shade700 : Colors.orange.shade700;

    return Card(
      margin: EdgeInsets.zero,
      elevation: 10,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.only(topLeft: Radius.circular(20), topRight: Radius.circular(20))),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("Xe được chọn: ${vehicle.name}", style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text("Trạng thái: $statusText", style: TextStyle(fontSize: 14, color: statusColor, fontWeight: FontWeight.w500)),
                  if (vehicle.batteryLevel != null) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(Icons.battery_charging_full, size: 14, color: Colors.grey.shade600),
                        const SizedBox(width: 4),
                        Text('Pin: ${vehicle.batteryLevel}%', style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
                      ],
                    ),
                  ],
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(Icons.location_on, size: 14, color: Colors.grey.shade600),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          vehicle.address ?? "Đang lấy địa chỉ...",
                          style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            TextButton.icon(
              icon: const Icon(Icons.history),
              label: const Text('Lịch sử'),
              onPressed: () async {
                viewModel.startHistoryView(vehicle);

                final result = await Navigator.push<Map<String, dynamic>>( // Nhận về Map
                  context,
                  MaterialPageRoute(
                    builder: (context) => TripHistoryScreen(
                      vehicleId: vehicle.id,
                      vehicleName: vehicle.name,
                    ),
                  ),
                );

                if (result != null && mounted) {
                  final route = result['route'] as List<LatLng>;
                  final date = result['date'] as DateTime;
                  viewModel.displayHistoricalTrip(route, date);
                } else {
                  viewModel.exitHistoryView();
                }
              },
            )
          ],
        ),
      ),
    );
  }

  Widget _buildNavigationSummaryPanel(BuildContext context, MapViewModel viewModel, Trip trip, Vehicle vehicle) {
    final journeyType = trip.isOnReturnJourney ? "về" : "đi";
    return GestureDetector(
      onTap: viewModel.toggleNavigationPanel,
      child: Card(
        margin: EdgeInsets.zero,
        elevation: 10,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.only(topLeft: Radius.circular(20), topRight: Radius.circular(20))),
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text("Đang theo dõi: ${vehicle.name}", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: trip.isOnReturnJourney ? Colors.purple : Theme.of(context).primaryColor)),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(Icons.location_on, size: 14, color: Colors.grey.shade600),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                vehicle.address ?? "Đang cập nhật địa chỉ...",
                                style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        RichText(
                          text: TextSpan(
                            style: const TextStyle(color: Colors.black87, fontSize: 22, height: 1.4),
                            children: [
                              TextSpan(text: '${viewModel.translateDuration(trip.durationText)} ',
                                  style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green)),
                              TextSpan(text: '(${trip.distanceText})',
                                  style: const TextStyle(color: Colors.grey, fontSize: 18)),
                            ],
                          ),
                        ),
                        Text('Chặng $journeyType ${trip.currentWaypointIndex}/${trip.waypoints.length - 1} tới ${trip.destinationName}',
                            style: const TextStyle(color: Colors.grey, fontSize: 14),
                            overflow: TextOverflow.ellipsis, maxLines: 1),
                      ],
                    ),
                  ),
                  Icon(viewModel.isNavigationPanelExpanded ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_up, color: Colors.grey, size: 30),
                ],
              ),
              if (viewModel.isNavigationPanelExpanded) ...[
                const Divider(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: viewModel.cancelTripOrPlan,
                    child: const Text('HỦY HÀNH TRÌNH', style: TextStyle(color: Colors.red)),
                    style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.red), padding: const EdgeInsets.symmetric(vertical: 14)),
                  ),
                ),
              ]
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMapActionButtons(BuildContext context, MapViewModel viewModel) {
    final color = Theme.of(context).primaryColor;
    return Positioned(
      top: 200, right: 10,
      child: Column(
        children: [
          FloatingActionButton(
              onPressed: _showMapTypeDialog,
              backgroundColor: Colors.white,
              heroTag: 'mapTypeBtn',
              child: Icon(Icons.layers, color: color)
          ),
          const SizedBox(height: 12),
          FloatingActionButton(onPressed: () {
            final vehicle = viewModel.vehicles[viewModel.focusedVehicleId];
            if (vehicle != null) {
              _mapCtrl?.animateCamera(CameraUpdate.newLatLngZoom(vehicle.position, 16));
            }
          }, backgroundColor: Colors.white, heroTag: 'myLocationBtn', child: Icon(Icons.center_focus_strong, color: color)),
          const SizedBox(height: 12),
          FloatingActionButton(onPressed: () => _showVehicleSelector(context, viewModel), backgroundColor: Colors.white, heroTag: 'vehicleSelectBtn', child: Icon(Icons.drive_eta, color: color)),
          if (viewModel.focusedVehicleId != null && (viewModel.activeTrips.containsKey(viewModel.focusedVehicleId!) || viewModel.isViewingHistory)) ...[
            const SizedBox(height: 12),
            FloatingActionButton(
              heroTag: 'toggleWaypointsBtn',
              onPressed: viewModel.toggleWaypoints,
              backgroundColor: Colors.white,
              tooltip: viewModel.showWaypoints ? 'Ẩn các chặng' : 'Hiện các chặng',
              child: Icon(viewModel.showWaypoints ? Icons.visibility_off : Icons.visibility, color: color),
            ),
          ]
        ],
      ),
    );
  }
}