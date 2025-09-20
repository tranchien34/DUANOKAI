import 'package:geolocator/geolocator.dart';

class LocationService {
  /// Kiểm tra và yêu cầu quyền truy cập vị trí.
  /// Trả về vị trí hiện tại nếu được cấp quyền, ngược lại ném ra exception.
  Future<Position> grantPermissionAndGetPosition() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return Future.error('Dịch vụ vị trí đã bị tắt.');
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        return Future.error('Quyền truy cập vị trí bị từ chối.');
      }
    }

    if (permission == LocationPermission.deniedForever) {
      return Future.error('Quyền truy cập vị trí bị từ chối vĩnh viễn, không thể yêu cầu lại.');
    }

    return await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high);
  }

  /// Cung cấp một Stream để lắng nghe sự thay đổi vị trí.
  Stream<Position> getPositionStream() {
    const locationSettings = LocationSettings(
        accuracy: LocationAccuracy.high, distanceFilter: 10);
    return Geolocator.getPositionStream(locationSettings: locationSettings);
  }
}