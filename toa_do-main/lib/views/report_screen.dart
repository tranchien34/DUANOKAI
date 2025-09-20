import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../views/report_generator.dart'; // Import file dịch vụ tạo PDF
import '../trip_history_screen.dart'; // Import để dùng class DailyTripData

class ReportScreen extends StatelessWidget {
  final String vehicleName;
  // NHẬN DỮ LIỆU ĐƯỢC TRUYỀN SANG TỪ CONSTRUCTOR
  final List<DailyTripData> reportData;

  const ReportScreen({
    super.key,
    required this.vehicleName,
    required this.reportData,
  });

  @override
  Widget build(BuildContext context) {
    // --- TÍNH TOÁN CÁC SỐ LIỆU TỔNG HỢP ---

    // 1. Sắp xếp dữ liệu theo ngày tăng dần để lấy đúng ngày bắt đầu/kết thúc
    final sortedData = List<DailyTripData>.from(reportData)..sort((a, b) => a.date.compareTo(b.date));

    // 2. Tổng quãng đường của tất cả các ngày được chọn
    final int totalDistanceMeters = sortedData.fold(0, (sum, dayData) => sum + dayData.totalDistanceMeters);
    final String totalDistanceKm = (totalDistanceMeters / 1000).toStringAsFixed(1);

    // 3. Tổng số chuyến đi (mỗi cặp đi-về được tính là 1 chuyến)
    final int totalTrips = sortedData.fold(0, (sum, dayData) => sum + dayData.pairedTrips.length);

    // 4. Ngày đầu tiên và cuối cùng trong danh sách chọn
    final String startDate = DateFormat('dd/MM/yyyy').format(sortedData.first.date);
    final String endDate = DateFormat('dd/MM/yyyy').format(sortedData.last.date);


    return Scaffold(
      appBar: AppBar(
        title: Text('Báo cáo xe: $vehicleName'),
        backgroundColor: Colors.orange,
        titleTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 20,
          fontWeight: FontWeight.w500,
        ),
        iconTheme: const IconThemeData(
          color: Colors.white,
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          // Gọi hàm tạo PDF từ file report_generator.dart
          ReportGenerator.generateAndPrintReport(
            vehicleName: vehicleName,
            reportData: sortedData, // Truyền dữ liệu đã được sắp xếp
          );
        },
        label: const Text('Xuất File PDF'),
        icon: const Icon(Icons.picture_as_pdf),
        backgroundColor: Colors.orange,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 80.0), // Thêm padding dưới để nút không che nội dung
        children: [
          Text(
            'Tổng hợp hành trình',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            'Dữ liệu cho ${reportData.length} ngày đã chọn',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(color: Colors.grey.shade600),
            textAlign: TextAlign.center,
          ),
          if (reportData.length > 1)
            Text(
              'Từ $startDate đến $endDate',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(color: Colors.grey.shade600),
              textAlign: TextAlign.center,
            ),
          const SizedBox(height: 24),

          // --- Thẻ tóm tắt ---
          Card(
            elevation: 4,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            color: Colors.orange[50],
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _buildSummaryItem(context, Icons.drive_eta, '$totalTrips', 'Chuyến đi'),
                  _buildSummaryItem(context, Icons.route, '$totalDistanceKm km', 'Tổng quãng đường'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          // --- Chi tiết từng ngày ---
          Text(
            'Chi tiết theo ngày',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
          ),
          const Divider(height: 20),

          ...sortedData.map((dayData) {
            return Card(
              elevation: 2,
              margin: const EdgeInsets.only(bottom: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              child: Padding(
                padding: const EdgeInsets.all(12.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          DateFormat('dd/MM/yyyy', 'vi_VN').format(dayData.date),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                        Text(
                          DateFormat('EEEE', 'vi_VN').format(dayData.date),
                          style: TextStyle(color: Colors.grey.shade600),
                        ),
                      ],
                    ),
                    Text(
                      '${dayData.totalDistanceKm} km',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.orange),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ],
      ),
    );
  }

  Widget _buildSummaryItem(BuildContext context, IconData icon, String value, String label) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 32, color: Colors.orange.shade700),
        const SizedBox(height: 8),
        Text(
          value,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.bold,
            color: Colors.orange.shade800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(color: Colors.grey.shade700, fontSize: 14),
        ),
      ],
    );
  }
}