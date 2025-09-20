// test/widget_test.dart

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Import file main.dart nơi chứa MyApp
import 'package:code_vitri/main.dart';

void main() {
  testWidgets('App starts and displays AppBar title', (WidgetTester tester) async {
    // Build widget MyApp của chúng ta
    // Lưu ý: Chúng ta không thể test màn hình map ngay lập tức vì nó cần
    // các dịch vụ phức tạp (Provider, Firebase, MQTT).
    // Vì vậy, chúng ta chỉ test một thứ đơn giản là MyApp có chạy không.
    await tester.pumpWidget(const MyApp());

    // Kiểm tra xem tiêu đề trên AppBar có xuất hiện không
    expect(find.text('Bản đồ điều khiển qua MQTT'), findsOneWidget);
  });
}