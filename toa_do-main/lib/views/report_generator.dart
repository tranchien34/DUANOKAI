import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../trip_history_screen.dart';

class ReportGenerator {
  static Future<void> generateAndPrintReport({
    required String vehicleName,
    required List<DailyTripData> reportData,
  }) async {
    final doc = pw.Document();

    // Nạp font chữ tiếng Việt
    final fontData = await rootBundle.load("assets/fonts/Roboto-Italic-VariableFont_wdth,wght.ttf");
    final ttf = pw.Font.ttf(fontData);
    final boldFontData = await rootBundle.load("assets/fonts/Roboto-VariableFont_wdth,wght.ttf");
    final boldTtf = pw.Font.ttf(boldFontData);

    // Tính toán dữ liệu tổng hợp
    final totalDistanceMeters = reportData.fold(0, (sum, dayData) => sum + dayData.totalDistanceMeters);
    final totalDistanceKm = (totalDistanceMeters / 1000).toStringAsFixed(1);
    final totalTrips = reportData.fold(0, (sum, dayData) => sum + dayData.pairedTrips.length);
    final startDate = DateFormat('dd/MM/yyyy').format(reportData.first.date);
    final endDate = DateFormat('dd/MM/yyyy').format(reportData.last.date);
    final dateRange = reportData.length > 1 ? 'Từ $startDate đến $endDate' : 'Ngày $startDate';

    doc.addPage(
      pw.Page(
        theme: pw.ThemeData.withFont(base: ttf, bold: boldTtf),
        pageFormat: PdfPageFormat.a4,
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              _buildHeader(vehicleName, dateRange),
              pw.SizedBox(height: 20),
              _buildSummaryTable(reportData.length.toString(), totalTrips.toString(), '$totalDistanceKm km'),
              pw.SizedBox(height: 30),
              pw.Text('Chi tiết các ngày:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 16)),
              pw.Divider(thickness: 1, height: 10),
              _buildDetailsTable(reportData),
              pw.Spacer(),
              _buildFooter(),
            ],
          );
        },
      ),
    );

    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => doc.save(),
    );
  }

  static pw.Widget _buildHeader(String vehicleName, String dateRange) {
    return pw.Container(
      alignment: pw.Alignment.center,
      child: pw.Column(
        children: [
          pw.Text('BÁO CÁO HÀNH TRÌNH', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 24)),
          pw.SizedBox(height: 8),
          pw.Text('Xe: $vehicleName', style: const pw.TextStyle(fontSize: 16)),
          pw.SizedBox(height: 4),
          pw.Text(dateRange, style: const pw.TextStyle(fontSize: 14, color: PdfColors.grey600)),
        ],
      ),
    );
  }

  static pw.Widget _buildSummaryTable(String dayCount, String totalTrips, String totalDistance) {
    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey400),
      columnWidths: {
        0: const pw.FlexColumnWidth(1),
        1: const pw.FlexColumnWidth(2),
      },

      children: [
        _buildTableRow('Số ngày báo cáo:', '$dayCount ngày', isHeader: true),
        _buildTableRow('Tổng số chuyến đi:', totalTrips),
        _buildTableRow('Tổng quãng đường:', totalDistance),
      ],
    );
  }

  static pw.Widget _buildDetailsTable(List<DailyTripData> data) {
    final headers = ['STT', 'Ngày', 'Thứ', 'Quãng đường (km)'];
    final tableData = data.asMap().entries.map((entry) {
      final index = entry.key;
      final dayData = entry.value;
      return [
        (index + 1).toString(),
        DateFormat('dd/MM/yyyy').format(dayData.date),
        DateFormat('EEEE', 'vi_VN').format(dayData.date),
        dayData.totalDistanceKm,
      ];
    }).toList();

    return pw.Table.fromTextArray(
      headers: headers,
      data: tableData,
      headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white),
      headerDecoration: const pw.BoxDecoration(color: PdfColors.blueGrey),
      cellAlignment: pw.Alignment.centerRight,
      cellAlignments: {
        0: pw.Alignment.center,
        1: pw.Alignment.center,
        2: pw.Alignment.center,
      },
      border: pw.TableBorder.all(color: PdfColors.grey500),
    );
  }

  static pw.TableRow _buildTableRow(String title, String value, {bool isHeader = false}) {
    return pw.TableRow(
      decoration: isHeader ? const pw.BoxDecoration(color: PdfColors.grey200) : null,
      children: [
        pw.Padding(
          padding: const pw.EdgeInsets.all(6),
          child: pw.Text(title, style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.all(6),
          child: pw.Text(value),
        ),
      ],
    );
  }

  static pw.Widget _buildFooter() {
    return pw.Container(
      alignment: pw.Alignment.centerRight,
      child: pw.Text(
        'Báo cáo được tạo vào ngày ${DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now())}',
        style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey),
      ),
    );
  }
}